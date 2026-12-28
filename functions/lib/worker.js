// Runs the Apps Script files (tool/*.gs) unchanged in a worker thread.
// Apps Script calls block, so every network or lock call here waits for the
// main thread to do the real work (see runner.js).
'use strict';
const { workerData, receiveMessageOnPort, parentPort } = require('worker_threads');
const vm = require('vm');
const fs = require('fs');
const crypto = require('crypto');

const { files, call, args, state, token, port, signal } = workerData;
const flag = new Int32Array(signal);

function ask(op, data) {
  Atomics.store(flag, 0, 0);
  port.postMessage({ op, data });
  Atomics.wait(flag, 0, 0);
  const reply = receiveMessageOnPort(port).message;
  if (reply.error) throw new Error(reply.error);
  return reply.value;
}

const bytes = (v) => (Buffer.isBuffer(v) ? v
  : Array.isArray(v) ? Buffer.from(v.map((b) => b & 255)) : Buffer.from(String(v), 'utf8'));

function response(r) {
  const body = Buffer.from(r.body);
  return {
    getResponseCode: () => r.status,
    getContentText: () => body.toString('utf8'),
    getContent: () => body,
    getHeaders: () => r.headers,
  };
}

const UrlFetchApp = {
  fetch(url, opts = {}) {
    const headers = Object.assign({}, opts.headers);
    let body = opts.payload;
    if (body !== undefined && typeof body !== 'string') {
      body = new URLSearchParams(body).toString();
      headers['Content-Type'] = 'application/x-www-form-urlencoded';
    }
    if (opts.contentType) headers['Content-Type'] = opts.contentType;
    const method = String(opts.method || 'get').toUpperCase();
    const r = ask('fetch', { url, method, headers, body });
    if (!opts.muteHttpExceptions && r.status >= 400) {
      throw new Error('Request failed for ' + new URL(url).host + ' returned code ' + r.status);
    }
    return response(r);
  },
};

// Only what changed is written back, so two runs never wipe each other's keys.
const changed = { props: {}, cache: {} };

const props = state.props;
const properties = {
  getProperty: (k) => (k in props ? props[k] : null),
  setProperty: (k, v) => { props[k] = String(v); changed.props[k] = String(v); },
  deleteProperty: (k) => { delete props[k]; changed.props[k] = null; },
  getProperties: () => Object.assign({}, props),
};

const cached = state.cache;
const cache = {
  get: (k) => (cached[k] && cached[k].until > Date.now() ? cached[k].value : null),
  put(k, v, seconds = 600) {
    const value = String(v);
    if (value.length > 100000) throw new Error('Argument too large: value');
    cached[k] = changed.cache[k] = { value, until: Date.now() + Math.min(seconds, 21600) * 1000 };
  },
  remove(k) { delete cached[k]; changed.cache[k] = null; },
};

function formatDate(date, zone, pattern) {
  const p = {};
  new Intl.DateTimeFormat('en-GB', { timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23', weekday: 'short' })
    .formatToParts(date).forEach((x) => { p[x.type] = x.value; });
  const u = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].indexOf(p.weekday) + 1;
  const map = { yyyy: p.year, MM: p.month, dd: p.day, HH: p.hour, mm: p.minute, ss: p.second, u: String(u) };
  return pattern.replace(/yyyy|MM|dd|HH|mm|ss|u|[A-Za-z]/g, (t) => {
    if (!(t in map)) throw new Error('Date pattern not supported: ' + pattern);
    return map[t];
  });
}

const notHere = () => { throw new Error('Login emails are still sent by Apps Script.'); };
// Printing from a worker thread made the cloud logs show raw memory (other
// data next to the line). Lines go to the main thread as plain strings.
const say = (level) => (...parts) => ask('log', { level, text: parts.map(String).join(' ').slice(0, 2000) });
const out = { log: say('log'), warn: say('warn'), error: say('error') };

// The Auto Processor's summary email cannot be sent from here: it is put in an
// outbox in the database, and the Apps Script timer sends it (sendOutbox_).
const queueMail = (to, subject, body) => ask('mail', {
  to: String(to), subject: String(subject), body: String(body),
});

const context = vm.createContext({
  console: out, URL, URLSearchParams,
  UrlFetchApp,
  PropertiesService: { getScriptProperties: () => properties },
  CacheService: { getScriptCache: () => cache },
  LockService: { getScriptLock: () => ({
    tryLock: (ms) => {
      const got = ask('lock', { ms });
      if (!got) return false;
      for (const [to, from] of [[props, got.fresh.props], [cached, got.fresh.cache]]) {
        Object.keys(to).forEach((k) => delete to[k]);
        Object.assign(to, from);
      }
      return true;
    },
    releaseLock: () => ask('unlock', {}),
  }) },
  ScriptApp: { getOAuthToken: () => token },
  Utilities: {
    base64Encode: (v) => bytes(v).toString('base64'),
    computeDigest: (algorithm, v) => Array.from(crypto.createHash(algorithm).update(bytes(v)).digest()),
    DigestAlgorithm: { SHA_256: 'sha256' },
    formatDate,
    getUuid: () => crypto.randomUUID(),
    sleep: (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms),
  },
  ContentService: {
    MimeType: { JSON: 'json' },
    createTextOutput: (text) => ({ text, setMimeType() { return this; } }),
  },
  // Only the outbox sender and its test reach this; it queues like MailApp.
  GmailApp: { getAliases: () => [], sendEmail: queueMail },
  MailApp: { sendEmail: queueMail, getRemainingDailyQuota: notHere },
});

for (const file of files) {
  vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
}

let result = null;
let error = null;
try {
  const value = context[call](...args);
  result = value && typeof value.text === 'string' ? value.text : null;
} catch (e) {
  error = String((e && e.message) || e);
}
parentPort.postMessage({ result, error, changed });
