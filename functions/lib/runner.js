// Starts worker.js and does the slow work it asks for: network and lock.
'use strict';
const { Worker, MessageChannel } = require('worker_threads');
const path = require('path');

const FILES = ['otp_apps_script.gs', 'flipkart_sync.gs', 'flipkart_labels.gs', 'amazon_sync.gs'];

async function realFetch({ url, method, headers, body }) {
  const r = await fetch(url, { method, headers, body, signal: AbortSignal.timeout(60000) });
  return {
    status: r.status,
    headers: Object.fromEntries(r.headers),
    body: new Uint8Array(await r.arrayBuffer()),
  };
}

/**
 * Calls one script function. `io` has load(), save(changed), token(),
 * lock(ms), unlock(), mail(message) and optionally fetch(request).
 */
async function run(io, call, args = [], gas = path.join(__dirname, '..', 'gas')) {
  const state = await io.load();
  const token = await io.token();
  const signal = new SharedArrayBuffer(4);
  const flag = new Int32Array(signal);
  const { port1, port2 } = new MessageChannel();
  let held = false;

  const ops = {
    fetch: io.fetch || realFetch,
    // The state was loaded before the lock was ours: load it again, so this run
    // does not work from what was there before the last run saved.
    lock: async ({ ms }) => {
      held = await io.lock(ms);
      return held ? { fresh: await io.load() } : false;
    },
    unlock: async () => {},
    log: async ({ level, text }) => console[level](text),
    mail: (m) => io.mail(m),
  };
  port1.on('message', async ({ op, data }) => {
    let reply;
    try {
      reply = { value: await ops[op](data) };
    } catch (e) {
      reply = { error: String((e && e.message) || e) };
    }
    port1.postMessage(reply);
    Atomics.store(flag, 0, 1);
    Atomics.notify(flag, 0);
  });

  // `gas` and FILES are fixed by our code; nothing from a request reaches them.
  // nosemgrep: javascript.lang.security.audit.path-traversal.path-join-resolve-traversal.path-join-resolve-traversal
  const scripts = FILES.map((f) => path.join(gas, f));
  const worker = new Worker(path.join(__dirname, 'worker.js'), {
    workerData: { files: scripts, call, args, state, token, port: port2, signal },
    transferList: [port2],
  });
  try {
    const done = await new Promise((resolve, reject) => {
      worker.once('message', resolve);
      worker.once('error', reject);
      worker.once('exit', (code) => reject(new Error('Script stopped (' + code + ')')));
    });
    // Saved before the lock is given up, so the next run sees it.
    await io.save(done.changed);
    if (done.error) throw new Error(done.error);
    return done.result;
  } finally {
    if (held) await io.unlock();
    port1.close();
    await worker.terminate();
  }
}

module.exports = { run };
