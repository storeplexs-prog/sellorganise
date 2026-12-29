// Runs the real script files with a pretend network and database.
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const path = require('path');
const { run } = require('../lib/runner');
const { answer } = require('../lib/api');

const tool = path.join(__dirname, '..', '..', 'tool');

function fake(props = {}, reply = () => ({})) {
  const state = { props: Object.assign({}, props), cache: {} };
  const calls = [];
  const io = {
    calls, state, locked: false,
    load: async () => JSON.parse(JSON.stringify(state)),
    save: async (changed) => {
      for (const part of ['props', 'cache']) {
        for (const [k, v] of Object.entries(changed[part])) {
          if (v === null) delete state[part][k]; else state[part][k] = v;
        }
      }
    },
    token: async () => 'test-token',
    lock: async () => (io.locked ? false : (io.locked = true)),
    unlock: async () => { io.locked = false; },
    on: async () => true,
    fetch: async (r) => {
      calls.push(r);
      const { status = 200, body = {} } = reply(r);
      return { status, headers: {}, body: Buffer.from(JSON.stringify(body)) };
    },
  };
  return io;
}

test('a sync with no accounts runs, notes the time and lets the lock go', async () => {
  const io = fake();
  await run(io, 'flipkartSync', [], tool);
  assert.ok(io.state.cache.syncedAt);
  assert.strictEqual(io.locked, false);
});

test('a second run leaves it to the one that holds the lock', async () => {
  const io = fake();
  io.locked = true;
  await run(io, 'flipkartSync', [], tool);
  assert.strictEqual(io.calls.length, 0);
  assert.strictEqual(io.locked, true);
});

test('a Flipkart account: log in, read orders, keep the token', async () => {
  const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)' }, (r) => {
    if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
    if (r.url.includes(':runQuery')) return { body: [{}] };
    return { body: {} };
  });
  await run(io, 'flipkartSync', [], tool);
  const login = io.calls.find((c) => c.url.includes('/oauth/token'));
  assert.strictEqual(login.headers.Authorization, 'Basic ' + Buffer.from('id:secret').toString('base64'));
  assert.ok(io.calls.some((c) => c.url.includes('/shipments/filter') && c.method === 'POST'));
  assert.strictEqual(io.state.cache['fk_token'].value, 'tok');
});

test('only api actions are answered, and only for a signed-in user', async () => {
  const io = fake({}, () => ({ status: 401 }));
  const ask = async (b) => JSON.parse(await answer(io, 'POST', JSON.stringify(b)));
  assert.strictEqual((await ask({ action: 'reset', email: 'a@b.c' })).error, 'Unknown action');
  assert.strictEqual(io.calls.length, 0);
});

test('the script turns away a token that Firebase does not know', async () => {
  const io = fake({}, () => ({ status: 401 }));
  const r = JSON.parse(await answer(io, 'POST', JSON.stringify({ action: 'api_list', idToken: 'x' }), tool));
  assert.strictEqual(r.ok, false);
  assert.match(r.error, /sign in/i);
});

test('script lines are printed by the main thread, as plain text', async (t) => {
  const lines = [];
  t.mock.method(console, 'log', (...a) => lines.push(a));
  const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)' }, (r) => {
    if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
    if (r.url.includes(':runQuery')) return { body: [{}] };
    return { body: {} };
  });
  await run(io, 'flipkartSync', [], tool);
  const summary = lines.find((a) => String(a[0]).startsWith('Flipkart (Test):'));
  assert.ok(summary);
  assert.strictEqual(typeof summary[0], 'string');
  assert.strictEqual(summary.length, 1);
});

test('after the move, the script only sends what is in the outbox', async () => {
  const sent = [];
  const io = fake({ CLOUD: '1' }, (r) => (r.url.includes('/outbox?')
    ? { body: { documents: [{ name: 'projects/p/databases/(default)/documents/_server/state/outbox/1',
      fields: { to: { stringValue: 'a@b.c' }, subject: { stringValue: 'S' }, body: { stringValue: 'B' } } }] } }
    : { body: {} }));
  io.mail = async (m) => sent.push(m);
  await run(io, 'flipkartSync', [], tool);
  assert.deepStrictEqual(sent, [{ to: 'a@b.c', subject: 'S', body: 'B' }]);
  assert.deepStrictEqual(io.calls.map((c) => c.method), ['GET', 'DELETE']);
});


test('the quick look reads no shipped orders and no returns', async () => {
  const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)', FK_STARTED: 'x' }, (r) => {
    if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
    if (r.url.includes(':runQuery')) return { body: [{}] };
    return { body: {} };
  });
  await run(io, 'flipkartFast', [], tool);
  const asked = io.calls.map((c) => c.url + String(c.body ? Buffer.from(c.body) : '')).join(' ');
  assert.ok(asked.includes('preDispatch'));
  assert.ok(!asked.includes('postDispatch'));
  assert.ok(!asked.includes('/returns'));
  assert.strictEqual(io.locked, false);
});

test('a due schedule with no new order is still kept in the history', async () => {
  const hhmm = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kolkata', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(new Date());
  const text = (v) => ({ stringValue: v });
  const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)', FK_STARTED: 'x' }, (r) => {
    if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
    if (r.url.includes(':runQuery')) return { body: [{}] };
    if (r.url.includes('/settings/schedules')) {
      return { body: { fields: { list: { arrayValue: { values: [{ mapValue: { fields: {
        time: text(hhmm), on: { booleanValue: true },
        days: { arrayValue: { values: ['1', '2', '3', '4', '5', '6', '7'].map(text) } },
      } } }] } } } } };
    }
    return { body: {} };
  });
  await run(io, 'flipkartFast', [], tool);
  const saved = io.calls.map((c) => String(c.body ? Buffer.from(c.body) : '')).find((b) => b.includes('settings/autoRuns'));
  assert.ok(saved);
  assert.ok(saved.includes('Flipkart (Test)'));
});

test('with "process at once" on, a run with no new order leaves no history row', async () => {
  const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)', FK_STARTED: 'x' }, (r) => {
    if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
    if (r.url.includes(':runQuery')) return { body: [{}] };
    if (r.url.includes('/settings/schedules')) {
      return { body: { fields: { instant: { mapValue: { fields: { on: { booleanValue: true } } } } } } };
    }
    return { body: {} };
  });
  await run(io, 'flipkartFast', [], tool);
  assert.ok(io.calls.some((c) => c.url.includes('/shipments/filter/')));
  assert.ok(!io.calls.some((c) => String(c.body ? Buffer.from(c.body) : '').includes('settings/autoRuns')));
});

test('one account failing does not run the others again, and one email says so', async () => {
  const hhmm = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kolkata', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(new Date());
  const text = (v) => ({ stringValue: v });
  const sent = [];
  const io = fake({ FK_APP_ID: 'good', FK_APP_SECRET: 's', FK_ACCOUNT: 'Flipkart (Good)', FK_APP_ID_2: 'bad', FK_APP_SECRET_2: 's', FK_ACCOUNT_2: 'Flipkart (Bad)', FK_STARTED: 'x' }, (r) => {
    if (r.url.includes('/oauth/token')) {
      const bad = r.headers.Authorization === 'Basic ' + Buffer.from('bad:s').toString('base64');
      return bad ? { status: 401 } : { body: { access_token: 'tok' } };
    }
    if (r.url.includes(':runQuery')) return { body: [{ document: { name: 'x/members/a', fields: { email: text('a@b.c'), role: text('Admin') } } }] };
    if (r.url.includes('/settings/schedules')) {
      return { body: { fields: { list: { arrayValue: { values: [{ mapValue: { fields: {
        time: text(hhmm), on: { booleanValue: true },
        days: { arrayValue: { values: ['1', '2', '3', '4', '5', '6', '7'].map(text) } },
      } } }] } } } } };
    }
    return { body: {} };
  });
  io.mail = async (m) => { sent.push(m); };
  await run(io, 'flipkartFast', [], tool).catch(() => {});
  await run(io, 'flipkartFast', [], tool).catch(() => {});
  assert.strictEqual(sent.length, 1);
  assert.strictEqual(sent[0].to, 'a@b.c');
  assert.match(sent[0].body, /Flipkart \(Good\): ran, no new orders/);
  assert.match(sent[0].body, /Flipkart \(Bad\): could not run/);
  assert.ok(Object.keys(io.state.props).some((k) => k.endsWith('|Flipkart (Good)')));
});

test('a returns page that fails does not lose the newest returns', async () => {
  const item = (id) => ({ status: 'created', orderItems: [{ orderItemId: id, orderId: 'O' + id }] });
  const asked = [];
  let windows = 0;
  const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)', FK_STARTED: 'x' }, (r) => {
    if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
    if (r.url.includes(':runQuery')) return { body: [{}] };
    if (r.url.includes('source=courier_return')) {
      windows++;
      // The long period stops at its second page; a shorter one has the new return.
      return { body: windows === 1 ? { returnItems: [item('1')], nextUrl: '/sellers/v2/returns?next=2' } : { returnItems: [item('2')] } };
    }
    if (r.url.includes('next=2')) return { status: 500 };
    if (r.url.includes('orderItemIds=')) asked.push(r.url.split('orderItemIds=')[1]);
    return { body: {} };
  });
  await run(io, 'flipkartSync', [], tool);
  assert.ok(asked.includes('1'));
  assert.ok(asked.includes('2'));
  assert.strictEqual(windows, 2);
});

test('an order Flipkart calls upcoming does not stay marked packed', async () => {
  const saved = [];
  const later = new Date(Date.now() + 2 * 864e5).toISOString();
  const doc = { name: 'projects/p/databases/(default)/documents/orders/a', fields: {
    account: { stringValue: 'Flipkart (Test)' }, orderId: { stringValue: 'OD1' }, sku: { stringValue: 'x' },
    status: { stringValue: 'Ready to ship' }, picklist: { stringValue: 'AUTO-1' } } };
  const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)', FK_STARTED: 'x' }, (r) => {
    if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
    if (r.url.includes(':runQuery')) return { body: r.body.includes('OD1') ? [{ document: doc }] : [{}] };
    if (r.url.includes('/shipments/filter') && r.body.includes('APPROVED') && !r.body.includes('hold')) {
      return { body: { shipments: [{ shipmentId: 's1', dispatchAfterDate: later,
        orderItems: [{ orderItemId: '1', orderId: 'OD1', sku: 'x', status: 'APPROVED' }] }] } };
    }
    if (r.url.includes(':commit') && String(r.body).includes('orders/a')) saved.push(r.body);
    return { body: {} };
  });
  await run(io, 'flipkartSync', [], tool);
  const back = saved.map((b) => JSON.parse(b).writes[0].update.fields).find((f) => f.status);
  assert.strictEqual(back.status.stringValue, 'Pending');
  assert.strictEqual(back.picklist.stringValue, '');
});

test('an order marked ready on the panel shows as ready to dispatch', async () => {
  const saved = [];
  const doc = { name: 'projects/p/databases/(default)/documents/orders/a', fields: {
    account: { stringValue: 'Flipkart (Test)' }, orderId: { stringValue: 'OD1' }, sku: { stringValue: 'x' },
    status: { stringValue: 'Ready to ship' }, shipmentId: { stringValue: 's1' } } };
  const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)', FK_STARTED: 'x' }, (r) => {
    if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
    if (r.url.includes(':runQuery')) return { body: r.body.includes('OD1') ? [{ document: doc }] : [{}] };
    if (r.url.includes('/shipments/filter') && r.body.includes('READY_TO_DISPATCH')) {
      return { body: { shipments: [{ shipmentId: 's1',
        orderItems: [{ orderItemId: '1', orderId: 'OD1', sku: 'x', status: 'READY_TO_DISPATCH' }] }] } };
    }
    if (r.url.includes(':commit') && String(r.body).includes('orders/a')) saved.push(r.body);
    return { body: {} };
  });
  await run(io, 'flipkartSync', [], tool);
  const set = saved.map((b) => JSON.parse(b).writes[0].update.fields).find((f) => f.manifest);
  assert.match(set.manifest.stringValue, /^\d{4}-\d\d-\d\d$/);
});

test('a dispatch noted late takes the time Flipkart gave, never a later one', async () => {
  const given = Date.now() - 6 * 3600000;
  const at = async (noted) => {
    const saved = [];
    const doc = { name: 'projects/p/databases/(default)/documents/orders/a', fields: {
      account: { stringValue: 'Flipkart (Test)' }, orderId: { stringValue: 'OD1' }, sku: { stringValue: 'x' },
      status: { stringValue: 'Shipped' }, shipmentId: { stringValue: 's1' },
      tDispatched: { integerValue: String(noted) } } };
    const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)', FK_STARTED: 'x' }, (r) => {
      if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
      if (r.url.includes(':runQuery')) return { body: r.body.includes('OD1') ? [{ document: doc }] : [{}] };
      if (r.url.includes('/shipments/filter') && r.body.includes('"SHIPPED"')) {
        return { body: { shipments: [{ shipmentId: 's1', orderItems: [{ orderItemId: '1', orderId: 'OD1',
          sku: 'x', status: 'SHIPPED', updatedAt: new Date(given).toISOString() }] }] } };
      }
      if (r.url.includes(':commit') && String(r.body).includes('orders/a')) saved.push(r.body);
      return { body: {} };
    });
    await run(io, 'flipkartSync', [], tool);
    return saved.map((b) => JSON.parse(b).writes[0].update.fields).find((f) => f.tDispatched);
  };
  assert.strictEqual((await at(given + 4 * 3600000)).tDispatched.integerValue, String(given));
  assert.strictEqual(await at(given - 3600000), undefined);
});

test('an old parcel seen for the first time is not taken from stock again', async () => {
  const added = async (daysAgo) => {
    const saved = [];
    const io = fake({ FK_APP_ID: 'id', FK_APP_SECRET: 'secret', FK_ACCOUNT: 'Flipkart (Test)', FK_STARTED: 'x' }, (r) => {
      if (r.url.includes('/oauth/token')) return { body: { access_token: 'tok' } };
      if (r.url.includes(':runQuery')) return { body: [{}] };
      if (r.url.includes('/shipments/filter') && r.body.includes('"SHIPPED"')) {
        return { body: { shipments: [{ shipmentId: 's1', orderItems: [{ orderItemId: '1', orderId: 'OD1',
          sku: 'x', status: 'SHIPPED', orderDate: new Date(Date.now() - daysAgo * 864e5).toISOString() }] }] } };
      }
      if (r.url.includes('/orders?documentId=')) saved.push(JSON.parse(r.body).fields);
      return { body: {} };
    });
    await run(io, 'flipkartSync', [], tool);
    return saved[0];
  };
  assert.strictEqual((await added(9)).stockMove.stringValue, 'out');
  assert.strictEqual((await added(1)).stockMove, undefined);
});
