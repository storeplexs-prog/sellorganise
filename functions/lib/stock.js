// The app's automatic stock rules (lib/auto.dart, lib/ims/order_logic.dart),
// for the server. test/fixtures/stock_cases.json is run by both, so the two
// cannot drift apart.
//
// Shadow only: nothing here changes stock. Each time the app moves an order's
// stock, the server works out what it would have done and notes any difference.
'use strict';

const DEFAULT_PARTS = {
  'MS-LOCK2': { 'MS-LOCK1': 2 },
  'MS-C1-M': { 'MS-LOCK1': 1, 'MS-LIGHT-MC': 1 },
  'MS-C2-M': { 'MS-LOCK1': 2, 'MS-LIGHT-MC': 1 },
  'MS-C3-M': { 'MS-LOCK1': 1, 'MS-LIGHT-MC': 2 },
  'MS-C4-M': { 'MS-LOCK1': 2, 'MS-LIGHT-MC': 2 },
  'MS-C1-B': { 'MS-LOCK1': 1, 'MS-LIGHT-BL': 1 },
  'MS-C2-B': { 'MS-LOCK1': 2, 'MS-LIGHT-BL': 1 },
};

const s = (v) => (v === null || v === undefined ? '' : String(v));
const num = (v) => (typeof v === 'number' ? v : Number(s(v).trim()) || 0);

/** Date and time in India, as the sync saves them: "2026-12-29 15:06". */
const istNow = (at = Date.now()) => new Date(at + 19800000).toISOString().slice(0, 16).replace('T', ' ');

/** A new order the marketplace does not let you pack yet. */
function isUpcoming(o, now) {
  if (s(o.status) !== 'Pending' || o.picked === true) return false;
  return s(o.hold) === 'Yes' || s(o.dispatchAfter) > now;
}

const isPacked = (o) => o.labelAt != null || o.left === true || o.tDispatched != null;

/** 'out', 'in', 'damage' or null: what the order needs doing to the stock. */
function stockStep(o, now) {
  const status = s(o.status);
  const done = s(o.stockMove);
  const damaged = o.damaged === true;
  const takes = ['Pending', 'Ready to ship', 'Shipped', 'Delivered'].includes(status) &&
    !(status === 'Pending' && isUpcoming(o, now));
  const back = ['RTO', 'Customer return', 'Cancelled'].includes(status);
  if (done === '' && takes) return 'out';
  if (done === 'in' && !damaged && takes) return 'out';
  if (done === 'out' && back && s(o.putaway) === '' && (status !== 'Cancelled' || isPacked(o))) return null;
  if (done === 'out' && back) return 'in';
  if (done === 'in' && damaged) return 'damage';
  return null;
}

function msku(id, m) {
  const parts = {};
  if (m.parts && typeof m.parts === 'object') {
    for (const [k, v] of Object.entries(m.parts)) {
      const q = Math.trunc(num(v));
      if (q > 0) parts[k] = q;
    }
  } else {
    Object.assign(parts, DEFAULT_PARTS[s(m.code).trim() || id]);
  }
  const inv = {};
  for (const [shelf, c] of Object.entries(m.inv || {})) {
    if (c && typeof c === 'object') inv[shelf] = { good: num(c.good), bad: num(c.bad) };
  }
  return {
    code: s(m.code).trim() || id, kit: m.kit === true, shelf: s(m.shelf).trim() || 'Main',
    parts, inv, bundle: Object.keys(parts).length > 0,
  };
}

/** The master SKU an order belongs to, or null when its SKU is not linked. */
function codeFor(o, links, all) {
  if (s(o.stockCode) !== '') return all[s(o.stockCode)] ? s(o.stockCode) : null;
  const sku = s(o.sku).trim();
  const linked = links[(s(o.account) + '|' + sku).toLowerCase()];
  const code = linked !== undefined ? linked
    : Object.keys(all).find((c) => c.toLowerCase() === sku.toLowerCase());
  return code && all[code] ? code : null;
}

/**
 * What the app would do with this order now: null when nothing, else
 * { code, mark, changes: {"code|shelf|good": pieces}, problem }.
 */
function decide(o, links, all, now) {
  const step = stockStep(o, now);
  if (!step) return null;
  const code = codeFor(o, links, all);
  if (!code) return { code: null, mark: null, changes: {}, problem: 'SKU is not linked' };
  const m = all[code];
  const virtual = m.bundle && !m.kit;
  const counted = virtual
    ? Object.keys(m.parts).every((c) => all[c] && Object.keys(all[c].inv).length)
    : Object.keys(m.inv).length > 0;
  if (step === 'out' && !counted) return { code, mark: 'skip', changes: {}, problem: null };

  const qty = num(o.qty) <= 0 ? 1 : num(o.qty);
  const lines = virtual ? Object.entries(m.parts).map(([c, q]) => [c, q * qty]) : [[code, qty]];
  const changes = {};
  const add = (c, shelf, good, pieces) => {
    const key = c + '|' + shelf + '|' + (good ? 'good' : 'bad');
    changes[key] = (changes[key] || 0) + pieces;
  };
  const fail = (problem) => ({ code, mark: null, changes: {}, problem });

  for (const [c, pieces] of lines) {
    const item = all[c];
    if (!item) return fail(c + ' is not in your master SKUs');
    if (!(pieces > 0) || !Number.isInteger(pieces)) return fail('quantity must be a whole number');
    const have = (shelf) => (item.inv[shelf] || {}).good || 0;
    if (step === 'out') {
      // The home shelf first, then the others by name.
      let left = pieces;
      for (const shelf of [item.shelf, ...Object.keys(item.inv).filter((x) => x !== item.shelf).sort()]) {
        const take = Math.min(have(shelf), left);
        if (take <= 0) continue;
        add(c, shelf, true, -take);
        left -= take;
      }
      if (left > 0) return fail('not enough stock of ' + c);
    } else if (step === 'damage') {
      if (have(item.shelf) < pieces) return fail('not enough stock of ' + c);
      add(c, item.shelf, true, -pieces);
      add(c, item.shelf, false, pieces);
    } else {
      add(c, item.shelf, o.damaged !== true, pieces);
    }
  }
  return { code, mark: step === 'damage' ? 'damaged' : step, changes, problem: null };
}

/**
 * Compares one stock move the app made with what the server would have done.
 * [before] is the order as the app saw it. Returns 'same', 'differs' or
 * 'manual' (a move the automatic rules would not make, such as a putaway).
 */
function compare(before, after, links, all, now) {
  const want = decide(before, links, all, now);
  if (!want) return { result: 'manual' };
  // Stock has already moved by now, so "not enough" says nothing here.
  const mark = want.mark || { out: 'out', in: 'in', damage: 'damaged' }[stockStep(before, now)];
  const same = mark === s(after.stockMove) && want.code === s(after.stockCode);
  return { result: same ? 'same' : 'differs', want: { mark, code: want.code } };
}

module.exports = { istNow, isUpcoming, isPacked, stockStep, msku, codeFor, decide, compare };
