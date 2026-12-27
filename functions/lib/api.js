// The app's marketplace actions (api_*). The script itself checks the
// sign-in token and that the user is an admin.
'use strict';
const { run } = require('./runner');

async function answer(io, method, rawBody, gas) {
  const fail = (error) => JSON.stringify({ ok: false, error });
  try {
    if (method !== 'POST') return JSON.stringify({ ok: true, service: 'SellOrganise sync' });
    const contents = String(rawBody || '{}');
    if (String(JSON.parse(contents).action).indexOf('api_') !== 0) return fail('Unknown action');
    if (!(await io.on())) return fail('The cloud sync is not switched on yet.');
    return await run(io, 'doPost', [{ postData: { contents } }], gas);
  } catch (e) {
    console.error(e);
    return fail(String((e && e.message) || e));
  }
}

module.exports = { answer };
