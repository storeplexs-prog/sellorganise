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
const { prune } = require('./lib/prune');
const { enquire } = require('./lib/enquiry');
const { onDocumentUpdated } = require('firebase-functions/v2/firestore');
const stock = require('./lib/stock');

initializeApp();
const auth = new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/cloud-platform'] });
const io = () => Object.assign(store(getFirestore(), FieldValue), { token: () => auth.getAccessToken() });

const base = { region: 'asia-south1', memory: '512MiB', timeoutSeconds: 540 };

exports.sync = onSchedule(
  Object.assign({ schedule: 'every 5 minutes', maxInstances: 1, retryCount: 0 }, base),
  async () => {
    const x = io();
    if (await x.on()) await run(x, 'flipkartSync');
  });

exports.api = onRequest(
  Object.assign({ cors: true, maxInstances: 5, invoker: 'public' }, base),
  async (req, res) => {
    const x = io();
    res.type('application/json').send(await answer(x, req.method, req.rawBody));
  });

exports.tidy = onSchedule(
  Object.assign({ schedule: 'every day 03:30', timeZone: 'Asia/Kolkata', maxInstances: 1 }, base),
  async () => {
    console.log('Old labels deleted: ' + await prune(getFirestore(), Date.now()));
  });

exports.enquiry = onRequest(
  {
    region: 'asia-south1', memory: '256MiB', timeoutSeconds: 30, maxInstances: 2, invoker: 'public',
    cors: ['https://sellorganise.online', 'https://www.sellorganise.online'],
  },
  async (req, res) => {
    try {
      if (req.method !== 'POST') return res.json({ ok: true, service: 'SellOrganise enquiry' });
      return res.json(await enquire(getFirestore(), req.body, Date.now()));
    } catch (e) {
      console.error('Enquiry failed: ' + e.message);
      return res.json({ ok: false, error: 'Could not send just now.' });
    }
  });

// Shadow run of the stock rules on the server: compares, never changes stock.
exports.stockShadow = onDocumentUpdated(
  { document: 'orders/{id}', region: 'asia-south1', memory: '256MiB', timeoutSeconds: 60, maxInstances: 3 },
  async (event) => {
    const before = event.data.before.data();
    const after = event.data.after.data();
    if ((before.stockMove || '') === (after.stockMove || '')) return;
    const db = getFirestore();
    const [skus, maps] = await Promise.all([
      db.collection('masterSkus').get(), db.collection('listingMap').get()]);
    const all = {};
    skus.forEach((d) => { all[d.id] = stock.msku(d.id, d.data()); });
    const links = {};
    maps.forEach((d) => {
      const x = d.data();
      if (x.master) links[((x.account || '') + '|' + (x.sku || '')).toLowerCase()] = String(x.master);
    });
    const got = stock.compare(before, after, links, all, stock.istNow(Date.parse(event.time)));
    await db.doc('_server/state/shadow/count').set({ [got.result]: FieldValue.increment(1) }, { merge: true });
    if (got.result === 'differs') {
      console.warn('STOCK SHADOW differs: order ' + (after.orderId || '') + ', app ' +
        after.stockMove + ' ' + after.stockCode + ', server ' + got.want.mark + ' ' + got.want.code);
    }
  });
