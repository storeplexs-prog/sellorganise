// SellOrganise marketplace sync on Cloud Functions. Same code as the Apps
// Script (tool/*.gs, copied to gas/ at deploy). Login codes and emails stay
// on Apps Script. Nothing here runs until the switch is on (lib/store.js).
'use strict';
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { onRequest } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { GoogleAuth } = require('google-auth-library');
const { run } = require('./lib/runner');
const { store } = require('./lib/store');
const { answer } = require('./lib/api');

initializeApp();
const auth = new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/cloud-platform'] });
const io = () => Object.assign(store(getFirestore(), FieldValue), { token: () => auth.getAccessToken() });

const base = { region: 'asia-south1', memory: '512MiB', timeoutSeconds: 540 };

// The scheduler's shortest step is a minute, so each call looks twice, 30
// seconds apart. Everything slow is read every fifth minute only. A smaller
// processor keeps the waiting cheap.
exports.sync = onSchedule(
  Object.assign({ schedule: 'every 1 minutes', maxInstances: 1, retryCount: 0 }, base,
    { cpu: 'gcf_gen1', concurrency: 1 }),
  async () => {
    const x = io();
    if (!(await x.on())) return;
    const started = Date.now();
    await run(x, new Date().getMinutes() % 5 ? 'flipkartFast' : 'flipkartSync');
    const wait = started + 30000 - Date.now();
    if (wait < 0) return; // a long run: the next call is close enough
    await new Promise((r) => setTimeout(r, wait));
    await run(x, 'flipkartFast');
  });

exports.api = onRequest(
  Object.assign({ cors: true, maxInstances: 5, invoker: 'public' }, base),
  async (req, res) => {
    const x = io();
    res.type('application/json').send(await answer(x, req.method, req.rawBody));
  });
