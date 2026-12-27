// The website's enquiry form. Saves the enquiry where no app user can read it
// and queues one email to the company (Apps Script sends the outbox).
'use strict';
const TO = 'storeplexs@gmail.com';
const PER_DAY = 40; // so a robot cannot fill the database or the mail quota
const FIELDS = { name: 80, company: 100, city: 60, product: 40, phone: 15, email: 120, orders: 20, channel: 30, message: 1000 };

/** The cleaned enquiry, or a text saying what is wrong. Null = a robot. */
function check(body) {
  if (!body || typeof body !== 'object') return 'Please fill the form again.';
  // Hidden box people never see. Its name means nothing to autofill.
  if (body.so_trap) return null;
  const q = {};
  for (const [k, max] of Object.entries(FIELDS)) {
    let v = String(body[k] || '').trim().slice(0, max);
    if (k !== 'message') v = v.replace(/[\r\n\t]+/g, ' ');
    q[k] = v;
  }
  if (!q.name) return 'Please write your name.';
  if (!/^[0-9+ -]{10,15}$/.test(q.phone)) return 'Please check the mobile number.';
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(q.email)) return 'Please check the email address.';
  return q;
}

async function enquire(db, body, now) {
  const q = check(body);
  if (q === null) return { ok: true };
  if (typeof q === 'string') return { ok: false, error: q };
  const day = new Date(now + 330 * 60000).toISOString().slice(0, 10); // India
  const counter = db.doc('_server/state/private/enquiries');
  const allowed = await db.runTransaction(async (t) => {
    const d = (await t.get(counter)).data() || {};
    const count = d.day === day ? Number(d.count) || 0 : 0;
    if (count >= PER_DAY) return false;
    t.set(counter, { day, count: count + 1 });
    return true;
  });
  if (!allowed) return { ok: false, error: 'We cannot take more enquiries today.' };
  await db.collection('_server/state/enquiries').add(Object.assign({ at: now }, q));
  await db.collection('_server/state/outbox').add({
    to: TO,
    subject: ('Website enquiry: ' + q.name + (q.company ? ', ' + q.company : '')).slice(0, 150),
    body: Object.keys(FIELDS).map((k) => k + ': ' + q[k]).join('\n'),
  });
  return { ok: true };
}

module.exports = { enquire, check, PER_DAY };
