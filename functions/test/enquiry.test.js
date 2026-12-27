'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { enquire, check, PER_DAY } = require('../lib/enquiry');

const good = { name: 'Asha\nX', phone: '9876543210', email: 'a@b.co', message: 'Hi' };

function fakeDb() {
  const added = {};
  let counter;
  return {
    added,
    doc: () => ({}),
    runTransaction: (f) => f({
      get: async () => ({ data: () => counter }),
      set: (_, v) => { counter = v; },
    }),
    collection: (path) => ({ add: async (v) => (added[path] = added[path] || []).push(v) }),
  };
}

test('a good enquiry is saved and one email queued to us only', async () => {
  const db = fakeDb();
  assert.deepStrictEqual(await enquire(db, Object.assign({ to: 'x@evil.com' }, good), 0), { ok: true });
  const mail = db.added['_server/state/outbox'];
  assert.strictEqual(mail.length, 1);
  assert.strictEqual(mail[0].to, 'storeplexs@gmail.com');
  assert.ok(!mail[0].subject.includes('\n'));
});

test('bad input is refused and a robot saves nothing', async () => {
  assert.strictEqual(typeof check({ name: 'a', phone: '12', email: 'a@b.co' }), 'string');
  const db = fakeDb();
  assert.deepStrictEqual(await enquire(db, Object.assign({ so_trap: 'spam' }, good), 0), { ok: true });
  assert.deepStrictEqual(db.added, {});
});

test('only so many a day', async () => {
  const db = fakeDb();
  for (let i = 0; i < PER_DAY; i++) assert.ok((await enquire(db, good, 0)).ok);
  assert.ok(!(await enquire(db, good, 0)).ok);
});
