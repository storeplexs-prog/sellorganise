'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { decide, compare, msku, istNow } = require('../lib/stock');

const shared = JSON.parse(fs.readFileSync(path.join(__dirname, '..', '..', 'test', 'fixtures', 'stock_cases.json')));
const all = Object.fromEntries(Object.entries(shared.skus).map(([k, v]) => [k, msku(k, v)]));
const now = '2026-12-29 12:00';

for (const c of shared.cases) {
  test('stock: ' + c.name, () => {
    const got = decide(c.order, shared.links, all, now);
    if (c.mark === null) return assert.strictEqual(got, null);
    assert.deepStrictEqual([got.mark, got.code, got.changes], [c.mark, c.code, c.changes]);
  });
}

test('stock: a move by the app is compared with the server answer', () => {
  const before = shared.cases[0].order;
  const moved = (mark, code) => Object.assign({}, before, { stockMove: mark, stockCode: code });
  assert.strictEqual(compare(before, moved('out', 'LOCK'), shared.links, all, now).result, 'same');
  assert.strictEqual(compare(before, moved('out', 'LIGHT'), shared.links, all, now).result, 'differs');
  const done = moved('out', 'LOCK');
  assert.strictEqual(compare(done, moved('in', 'LOCK'), shared.links, all, now).result, 'manual');
});

test('stock: India time', () => {
  assert.strictEqual(istNow(Date.UTC(2026, 11, 29, 9, 36)), '2026-12-29 15:06');
});
