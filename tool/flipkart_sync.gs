/**
 * SellOrganise - Flipkart order sync (Google Apps Script).
 * Add as a new script file in the same project as the login codes, so it
 * already has permission to write to the Firebase project.
 *
 * Script properties (Project Settings > Script properties):
 *   FK_APP_ID      Flipkart application ID
 *   FK_APP_SECRET  Flipkart application secret
 *   FK_ACCOUNT     account name in the app, e.g. Flipkart (BalakBazaar)
 *   FK_APP_ID_2, FK_APP_SECRET_2, FK_ACCOUNT_2   optional second account
 * Then run flipkartSync once, and add a time trigger: every 5 minutes.
 *
 * The timer reads orders and, when the stock switch of an account is on,
 * sends its stock. An order is packed or marked ready only when an admin
 * presses that button in the app, or saves an active Auto Processor schedule
 * with Manifest ticked. Nothing is ever cancelled.
 */
const FK_HOST = 'https://api.flipkart.net';
const FK_PROJECT = 'sellorganise-6878f';
const FK_DOCS = 'https://firestore.googleapis.com/v1/projects/' + FK_PROJECT +
  '/databases/(default)/documents';
const FK_DAYS = 10;
const FK_RETURN_DAYS = 90;
const FK_HISTORY_DAYS = 90; // older orders are brought in once, to search
const FK_RANK = { 'Pending': 1, 'Ready to ship': 2, 'Shipped': 3, 'Delivered': 4,
  'Cancelled': 5, 'RTO': 5, 'Customer return': 5 };

function flipkartSync() {
  // Moved to Cloud Functions: two syncs must never run side by side.
  if (PropertiesService.getScriptProperties().getProperty('CLOUD') === '1') {
    sendOutbox_(); // the cloud sync cannot send email itself
    return;
  }
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(1000)) return; // the last run is still going
  const started = Date.now();
  try {
    CacheService.getScriptCache().put('syncedAt', String(started), 240);
    const props = PropertiesService.getScriptProperties();
    const errors = [];
    const skipped = [];
    fkConnections_(props, skipped).forEach(function (c) {
      if (!chanOn_(c.account, 'active')) { // switched off in the app
        fkReport_(c.account, false, 'Switched off. Turn it on in Channel options.');
        return;
      }
      try {
        fkAccount_(props, c.n, c.id, c.secret, c.account, started);
        fkReport_(c.account, true, '');
      } catch (e) {
        errors.push(c.account + ': ' + e.message);
        fkReport_(c.account, false, e.message);
      }
    });
    // Said on the Channels page, so an account is never left silently unchecked.
    skipped.forEach(function (c) {
      fkReport_(c.account, false, 'This Application ID is already used by ' + c.other +
        '. Create an API app inside this account\'s own Flipkart login and add its ID and secret.');
    });
    try {
      fkSchedules_(props); // flipkart_labels.gs: Auto Processor with the PC off
    } catch (e) {
      errors.push('Schedules: ' + e.message);
    }
    amazonSync(); // amazon_sync.gs, on the same timer
    fkHistory_(props, started);
    azHistory_(props, started); // amazon_sync.gs
    try {
      photoSync_(props, started); // flipkart_labels.gs
    } catch (e) {
      errors.push('Pictures: ' + e.message);
    }
    // Not thrown: the app shows it, and a timer would mail every failure.
    if (errors.length) console.error(errors.join(' | '));
  } finally {
    lock.releaseLock();
  }
}

/**
 * The quick look between two full syncs (Cloud Functions, every 30 seconds):
 * open, held and cancelled Flipkart orders, Auto Processor and stock.
 */
function flipkartFast() {
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(1000)) return;
  const started = Date.now();
  try {
    const props = PropertiesService.getScriptProperties();
    fkConnections_(props).forEach(function (c) {
      // A new account's first read belongs to the full sync.
      if (!chanOn_(c.account, 'active') || !props.getProperty('FK_STARTED' + c.n)) return;
      try {
        fkAccount_(props, c.n, c.id, c.secret, c.account, started, true);
        fkReport_(c.account, true, '');
      } catch (e) {
        console.error(c.account + ': ' + e.message);
        fkReport_(c.account, false, e.message);
      }
    });
    try {
      fkSchedules_(props);
    } catch (e) {
      console.error('Schedules: ' + e.message);
    }
  } finally {
    lock.releaseLock();
  }
}

function fkAccount_(props, n, id, secret, account, started, fast) {
  const token = fkToken_(n, id, secret);
  const first = !props.getProperty('FK_STARTED' + n);
  if (first) fkEnsureAccount_(account);
  const now = new Date();
  const from = new Date(now.getTime() - FK_DAYS * 864e5).toISOString();
  const range = { from: from, to: now.toISOString() };

  const items = {};
  const add = function (list) {
    list.forEach(function (x) {
      const old = items[x.id];
      if (!old || FK_RANK[x.status] > FK_RANK[old.status]) items[x.id] = x;
    });
  };
  const orders = chanOn_(account, 'orderSync'); // the channel's switch
  if (orders) {
  add(fkShipments_(token, { type: 'preDispatch', orderDate: range,
    states: ['APPROVED', 'PACKING_IN_PROGRESS', 'PACKED', 'FORM_FAILED', 'READY_TO_DISPATCH'] }));
  try {
    // Orders Flipkart is holding to verify: the panel counts them as upcoming.
    add(fkShipments_(token, { type: 'preDispatch', orderDate: range, hold: true,
      states: ['APPROVED'] }));
  } catch (e) {
    console.error(account + ' on hold: ' + e.message);
  }
  if (!fast) add(fkGone_(token, range, account));
  add(fkShipments_(token, { type: 'cancelled', cancellationDate: range, states: ['CANCELLED'] }));
  }

  // A parcel that left may drop out of the lists above: ask for it by name.
  if (orders && !fast) {
    try {
      add(fkLeft_(token, account, items));
    } catch (e) {
      console.error(account + ' dispatch check: ' + e.message);
    }
  }

  let added = 0, updated = 0, stopped = false;
  const cache = CacheService.getScriptCache();
  const keys = Object.keys(items);
  for (let i = 0; i < keys.length; i++) {
    if (Date.now() - started > 4.5 * 60000) { stopped = true; break; } // go on next run
    const x = items[keys[i]];
    const key = 'fk5_' + x.id;
    const seen = x.status + (x.dispatchAfter || '') + (x.hold || '') + (x.rtd ? 'r' : '') +
      (x.movedAt ? 'm' : ''); // looked at once more, to put its time right
    // Upcoming ones are checked at every full sync, in case the app marked one packed.
    if (cache.get(key) === seen && !(!fast && fkAhead_(x))) continue;
    const r = fkSave_(account, x, first);
    if (r === 'added') added++;
    if (r === 'updated') updated++;
    cache.put(key, seen, 21600);
  }

  // Open orders in the app must be the ones Flipkart lists as open.
  if (!fast && orders && !stopped) {
    try { fkMatchOrders_(account, items); } catch (e) { console.error(account + ' match: ' + e.message); }
  }

  // Returns change slowly and take many calls: every 30 minutes is enough.
  let returned = 0;
  if (!fast && orders && !cache.get('returnsAt' + n)) {
    returned = fkSyncReturns_(account, token, started);
    cache.put('returnsAt' + n, '1', 1800);
  }

  if (first && !stopped && orders) props.setProperty('FK_STARTED' + n, now.toISOString());
  // Kept on the order, so its page opens with everything already there.
  if (!fast) fkSaveDetails_(token, keys.map(function (k) { return items[k]; }), started);
  if (!stopped && chanOn_(account, 'inventorySync')) fkStockAccount_(account, token, started); // flipkart_labels.gs
  if (fast && !added && !updated) return; // nothing to say, twice a minute
  console.log(account + ': ' + keys.length + ' order items seen, ' + added + ' new, ' +
    updated + ' updated, ' + keys.filter(function (k) {
      return items[k].status === 'Pending' && (items[k].hold === 'Yes' ||
        items[k].dispatchAfter > fkIst_(new Date(), 'yyyy-MM-dd HH:mm'));
    }).length + ' upcoming, ' + returned + ' returns' + (stopped ? ' (more on next run)' : ''));
}

/**
 * A switch from the channel's Options in the app (settings/channel_<account>).
 * On until somebody switches it off.
 */
let chanSettings_ = null;
function chanOn_(account, key) {
  if (!chanSettings_) {
    chanSettings_ = {};
    azSettingsAll_().forEach(function (d) { chanSettings_[d._id] = d; });
  }
  const set = chanSettings_['channel_' + account.replace(/\//g, '-')];
  return !set || set[key] !== false;
}

/**
 * Buyer name, delivery place, courier and tracking of the orders still on
 * their way, a few shipments at a time.
 */
function fkSaveDetails_(token, list, started) {
  const cache = CacheService.getScriptCache();
  const orderOf = {};
  list.forEach(function (x) {
    if (['Pending', 'Ready to ship', 'Shipped'].indexOf(x.status) < 0 || !x.shipmentId) return;
    if (!cache.get('fkd_' + x.shipmentId + x.status)) orderOf[x.shipmentId] = x;
  });
  const ids = Object.keys(orderOf);
  for (let i = 0; i < ids.length; i += 20) {
    if (Date.now() - started > 4.5 * 60000) return; // the rest next time
    try {
      const res = fkCall_(token, FK_HOST + '/sellers/v3/shipments/' +
        ids.slice(i, i + 20).map(encodeURIComponent).join(','));
      (res.shipments || []).forEach(function (s) {
        const x = orderOf[s.shipmentId];
        if (!x) return;
        const d = fkDetailOf_(s);
        const changes = {};
        ['name', 'place', 'courier', 'tracking', 'pickupTracking'].forEach(function (k) {
          if (d[k]) changes[k === 'name' ? 'customer' : k] = d[k];
        });
        if (Object.keys(changes).length) {
          fkDb_(FK_DOCS + ':runQuery', 'post', { structuredQuery: {
            from: [{ collectionId: 'orders' }],
            where: { fieldFilter: { field: { fieldPath: 'orderId' }, op: 'EQUAL', value: { stringValue: x.orderId } } },
            limit: 20,
          } }).filter(function (r) { return fkReal_(r.document); }).forEach(function (r) {
            fkPatch_(r.document.name, changes);
          });
        }
        cache.put('fkd_' + s.shipmentId + x.status, '1', 21600);
      });
    } catch (e) {
      console.error('Details: ' + e.message);
      return;
    }
  }
}

/** Shown live on the app's Channels page. */
function fkReport_(account, ok, error) {
  const now = new Date();
  const f = { account: account, ok: ok, error: String(error).slice(0, 300), at: now };
  if (ok) f.okAt = now;
  try {
    fkPatch_('projects/' + FK_PROJECT + '/databases/(default)/documents/syncStatus/' +
      account.replace(/\//g, '-'), f);
  } catch (e) {
    console.error('Status not saved: ' + e.message);
  }
}

/** Flipkart accounts from the app's API page and from the old properties. */
function fkConnections_(props, skipped) {
  const out = [];
  ['', '_2'].forEach(function (n) {
    const id = props.getProperty('FK_APP_ID' + n);
    const secret = props.getProperty('FK_APP_SECRET' + n);
    if (id && secret) {
      out.push({ n: n, id: id.trim(), secret: secret.trim(),
        account: (props.getProperty('FK_ACCOUNT' + n) || 'Flipkart (BalakBazaar)').trim() });
    }
  });
  apiAll_(props).forEach(function (c) {
    if (c.portal !== 'Flipkart') return;
    const same = out.filter(function (o) { return o.id === c.fields.appId; })[0];
    if (same) {
      if (skipped && same.account !== c.account) skipped.push({ account: c.account, other: same.account });
      return;
    }
    out.push({ n: '_' + c.key, id: c.fields.appId, secret: c.fields.appSecret, account: c.account });
  });
  return out;
}

/* ---------- API connections page of the app ---------- */

// Keys are kept only here, in the script's private properties.
// The app can add or remove them but can never read them back.
const API_PORTALS = {
  Flipkart: ['appId', 'appSecret'],
  Amazon: ['sellerId', 'clientId', 'clientSecret', 'refreshToken'],
  Meesho: ['supplierId', 'apiToken'],
  Shopify: ['storeDomain', 'accessToken'],
  Etsy: ['shopName', 'apiKey', 'refreshToken'],
};

function apiAll_(props) {
  const all = props.getProperties();
  return Object.keys(all).filter(function (k) { return k.indexOf('API_') === 0; }).map(function (k) {
    const c = JSON.parse(all[k]);
    c.key = k;
    return c;
  });
}

// Which parts of the app open each action. Admins may do all of them.
const API_NEEDS = {
  api_check: ['Orders', 'Returns', 'Listings', 'Channels'],
  api_list: ['Orders', 'Returns', 'Inventory', 'Listings', 'Channels'],
  api_save: ['Channels'],
  api_remove: ['Channels'],
  api_listings: ['Listings', 'Inventory', 'Products'],
  api_fk_listings: ['Listings', 'Inventory', 'Products'],
  api_fk_catalog: ['Listings', 'Inventory', 'Products'],
  api_fk_price: ['Listings'],
  api_fk_cancel: ['Cancel orders'],
  api_fk_otc_start: ['Orders', 'Returns'],
  api_fk_otc_pickup: ['Orders', 'Returns'],
  api_fk_otc_tasks: ['Orders', 'Returns'],
  api_fk_otc_end: ['Orders', 'Returns'],
};

function apiAction_(user, req) {
  const action = String(req.action);
  const needs = API_NEEDS[action] || (action.indexOf('api_fk_') === 0 ? ['Orders'] : []);
  if (!may_(user.email, needs)) {
    return { ok: false, error: 'Your admin has not given you this access.' };
  }
  const props = PropertiesService.getScriptProperties();
  if (props.getProperty('CLOUD') === '1') { // an app from before the move
    return req.action === 'api_check' ? { ok: true }
      : { ok: false, error: 'Please update SellOrganise to use this.' };
  }
  if (req.action === 'api_list') {
    const list = apiAll_(props).map(function (c) {
      return { key: c.key, portal: c.portal, account: c.account };
    });
    if (props.getProperty('FK_APP_ID')) {
      list.push({ key: '', portal: 'Flipkart',
        account: props.getProperty('FK_ACCOUNT') || 'Flipkart (BalakBazaar)' });
    }
    return { ok: true, list: list };
  }
  if (req.action === 'api_check') {
    // Google allows a fixed number of web calls a day: no run right after one.
    if (Date.now() - Number(CacheService.getScriptCache().get('syncedAt') || 0) > 30000) flipkartSync();
    return { ok: true };
  }
  if (String(req.action).indexOf('api_fk_') === 0) return fkAction_(props, req); // flipkart_labels.gs
  if (req.action === 'api_listings') {
    CacheService.getScriptCache().remove('photoSync'); // bring the pictures too
    return azListings_(props, req); // amazon_sync.gs
  }
  if (req.action === 'api_remove') {
    if (String(req.key).indexOf('API_') === 0) props.deleteProperty(String(req.key));
    return { ok: true };
  }
  if (req.action === 'api_save') {
    const names = API_PORTALS[req.portal];
    const account = String(req.account || '').trim();
    if (!names || !account) return { ok: false, error: 'Choose a portal and give the account a name.' };
    const fields = {};
    for (let i = 0; i < names.length; i++) {
      const v = String((req.fields || {})[names[i]] || '').trim();
      if (!v) return { ok: false, error: 'Fill every box.' };
      fields[names[i]] = v;
    }
    props.setProperty('API_' + Utilities.getUuid(),
      JSON.stringify({ portal: req.portal, account: account, fields: fields }));
    fkEnsureAccount_(account);
    if (req.portal === 'Amazon') {
      try {
        azToken_({ key: '_new' + Date.now(), fields: fields });
      } catch (e) {
        return { ok: true, note: 'Saved, but ' + e.message };
      }
      return { ok: true, note: 'Connected. Orders will sync.' };
    }
    if (req.portal !== 'Flipkart') {
      return { ok: true, note: 'Saved. Order sync for ' + req.portal + ' is not built yet.' };
    }
    try {
      fkToken_('_new' + Date.now(), fields.appId, fields.appSecret);
    } catch (e) {
      return { ok: true, note: 'Saved, but ' + e.message };
    }
    return { ok: true, note: 'Connected. Orders will sync.' };
  }
  return { ok: false, error: 'Unknown action' };
}

/* ---------- Flipkart ---------- */

function fkToken_(n, id, secret) {
  const cache = CacheService.getScriptCache();
  const saved = cache.get('fk_token' + n);
  if (saved) return saved;
  const r = UrlFetchApp.fetch(FK_HOST + '/oauth-service/oauth/token?grant_type=client_credentials&scope=Seller_Api', {
    headers: { Authorization: 'Basic ' + Utilities.base64Encode(id + ':' + secret) },
    muteHttpExceptions: true,
  });
  if (r.getResponseCode() !== 200) {
    throw new Error('Flipkart login failed (' + r.getResponseCode() + '). Check the ID and secret. ' +
      r.getContentText().slice(0, 200));
  }
  const token = JSON.parse(r.getContentText()).access_token;
  cache.put('fk_token' + n, token, 21600);
  return token;
}

function fkUrl_(next) {
  if (next.indexOf('http') === 0) return next;
  return FK_HOST + (next.indexOf('/sellers') === 0 ? '' : '/sellers') + next;
}

function fkCall_(token, url, body) {
  const opts = { headers: { Authorization: 'Bearer ' + token }, muteHttpExceptions: true };
  if (body) {
    opts.method = 'post';
    opts.contentType = 'application/json';
    opts.payload = JSON.stringify(body);
  }
  const r = UrlFetchApp.fetch(url, opts);
  if (r.getResponseCode() !== 200) {
    throw new Error('Flipkart ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 300));
  }
  return JSON.parse(r.getContentText() || '{}');
}

function fkStatus_(t, type) {
  const s = String(t || '').toUpperCase();
  if (type === 'cancelled' || s === 'CANCELLED') return 'Cancelled';
  if (s === 'PACKED' || s === 'READY_TO_DISPATCH') return 'Ready to ship';
  if (s === 'SHIPPED' || s === 'PICKUP_COMPLETE') return 'Shipped';
  if (s === 'DELIVERED') return 'Delivered';
  if (type === 'postDispatch') return 'Shipped';
  return 'Pending';
}

function fkShipments_(token, filter) {
  const out = [];
  let res = fkCall_(token, FK_HOST + '/sellers/v3/shipments/filter/',
    { filter: filter, pagination: { pageSize: 20 } });
  for (let page = 0; page < 100; page++) {
    (res.shipments || []).forEach(function (sh) {
      (sh.orderItems || []).forEach(function (it) {
        const price = it.priceComponents || {};
        const id = String(it.orderItemId || it.orderId || '');
        if (!id) return;
        out.push({
          id: id,
          orderId: String(it.orderId || id),
          sku: String(it.sku || ''),
          qty: Number(it.quantity) || 1,
          amount: Number(price.sellingPrice || price.totalPrice) || null,
          date: String(it.orderDate || sh.orderDate || new Date().toISOString()).slice(0, 10),
          status: fkStatus_(it.status, filter.type),
          shipmentId: String(sh.shipmentId || ''),
          shipBy: fkIst_(sh.dispatchByDate, 'yyyy-MM-dd'),
          shipByAt: fkIst_(sh.dispatchByDate, 'yyyy-MM-dd HH:mm'),
          payment: String(it.paymentType || ''),
          title: String(it.title || ''),
          dispatchAfter: fkIst_(sh.dispatchAfterDate, 'yyyy-MM-dd HH:mm'),
          replacement: it.isReplacement ? 'Yes' : '',
          hold: sh.hold ? 'Yes' : '',
          // The panel's "To Dispatch": already marked ready there.
          rtd: String(it.status || '').toUpperCase() === 'READY_TO_DISPATCH',
          // When Flipkart last moved it: for a parcel that left, that is nearer
          // the truth than the minute our sync happened to see it.
          movedAt: /^(SHIPPED|PICKUP_COMPLETE|DELIVERED)$/.test(String(it.status || '').toUpperCase())
            ? Date.parse(it.updatedAt || sh.updatedAt || '') || 0 : 0,
        });
      });
    });
    if (!res.hasMore || !res.nextPageUrl) break;
    res = fkCall_(token, fkUrl_(res.nextPageUrl));
  }
  return out;
}

/**
 * Parcels that have left. Each state is asked for by itself: asked together,
 * Flipkart gave only some of the parcels its panel shows.
 */
function fkGone_(token, range, account) {
  let all = [];
  const count = {};
  ['SHIPPED', 'PICKUP_COMPLETE', 'DELIVERED'].forEach(function (state) {
    try {
      const got = fkShipments_(token, { type: 'postDispatch', orderDate: range, states: [state] });
      count[state] = got.length;
      all = all.concat(got);
    } catch (e) {
      count[state] = 'failed';
      console.error(account + ' ' + state + ': ' + e.message);
    }
  });
  console.log(account + ' left the warehouse: ' + JSON.stringify(count));
  return all;
}

/** Not open for packing yet: the panel counts it as upcoming. */
function fkAhead_(x) {
  return x.status === 'Pending' &&
    (x.hold === 'Yes' || x.dispatchAfter > fkIst_(new Date(), 'yyyy-MM-dd HH:mm'));
}

function fkIst_(value, pattern) {
  return value ? Utilities.formatDate(new Date(value), 'Asia/Kolkata', pattern) : '';
}

/** What Flipkart says about the shipment, without the empty values. */
function fkExtra_(x) {
  const out = {};
  ['shipmentId', 'shipBy', 'shipByAt', 'payment', 'title', 'dispatchAfter', 'replacement', 'hold'].forEach(function (k) {
    if (x[k]) out[k] = x[k];
  });
  if (x.rtd) out.manifest = fkIst_(new Date(), 'yyyy-MM-dd');
  return out;
}

/** The time field the order page shows for a status. */
const FK_TIME = { 'Ready to ship': 'tPacked', 'Shipped': 'tDispatched',
  'Delivered': 'tDelivered', 'Cancelled': 'tCancelled' };

/** Returns that are on the way or have arrived, with what the app shows. */
function fkReturns_(token, source, from) {
  const out = [];
  // createdAfter: Flipkart answers 500 to modifiedAfter for courier returns.
  let url = FK_HOST + '/sellers/v2/returns?source=' + source +
    '&createdAfter=' + encodeURIComponent(from);
  for (let page = 0; page < 40 && url; page++) {
    let res;
    try {
      try {
        res = fkCall_(token, url);
      } catch (e) {
        res = fkCall_(token, url); // Flipkart often answers the second time
      }
    } catch (e) {
      if (!page) throw e;
      // A later page failed: keep the returns already read, and say so.
      console.warn(source + ' page ' + (page + 1) + ': ' + e.message);
      out.cut = true;
      break;
    }
    (res.returnItems || res.returns || []).forEach(function (r) {
      const state = String(r.status || r.returnStatus || '').toLowerCase();
      // "created" = still coming, "completed" = reached you.
      const gone = /cancel|reject/.test(state);
      const arrived = /deliver|complet/.test(state) && !/out.?for|not|un/.test(state);
      (r.orderItems || [r]).forEach(function (x) {
        const id = String(x.orderItemId || r.orderItemId || '');
        if (!id) return;
        const fields = {};
        const put = function (name, value) { if (value) fields[name] = String(value); };
        put('retReason', [r.reason, r.subReason].filter(Boolean).join(', '));
        put('retTracking', r.trackingId);
        put('retCourier', r.courierName);
        put('retDate', String(r.approvedOn || r.createdDate || '').slice(0, 10));
        put('retState', state);
        put('retExpected', String(r.expectedDate || '').slice(0, 10));
        out.push({ id: id, orderId: String(x.orderId || r.orderId || id),
          qty: Number(x.quantity || r.quantity) || 1,
          date: String(r.orderDate || '').slice(0, 10),
          state: state || 'seen', gone: gone, arrived: arrived, fields: fields });
      });
    });
    url = res.nextUrl ? fkUrl_(res.nextUrl) : null;
  }
  return out;
}

/**
 * Returns of the longest period Flipkart answers for. It often fails on a long
 * one, or on its later pages, which hold the newest returns: shorter periods
 * are then read too, until one comes back whole.
 */
function fkRecentReturns_(account, token, source) {
  const periods = [FK_RETURN_DAYS, 30, 15, 7, 3, 1];
  let all = [];
  for (let i = 0; i < periods.length; i++) {
    try {
      const got = fkReturns_(token, source, new Date(Date.now() - periods[i] * 864e5).toISOString());
      all = all.concat(got);
      if (!got.cut) break;
    } catch (e) {
      console.error(account + ' ' + source + ' (' + periods[i] + ' days): ' + e.message);
    }
  }
  return all;
}

/** Keeps the app's returns the same as Flipkart's. Returns how many arrived. */
function fkSyncReturns_(account, token, started) {
  const cache = CacheService.getScriptCache();
  const byItem = {};
  ['courier_return', 'customer_return'].forEach(function (source) {
    fkRecentReturns_(account, token, source).forEach(function (ret) {
      // A cancelled request never hides a newer live one of the same item.
      if (byItem[ret.id] && ret.gone) return;
      ret.type = source === 'courier_return' ? 'Courier Return' : 'Customer Return';
      byItem[ret.id] = ret;
    });
  });
  let returned = 0;
  Object.keys(byItem).forEach(function (id) {
    if (Date.now() - started > 5 * 60000) return;
    const ret = byItem[id];
    const key = 'fkr5_' + id;
    const seen = ret.state + (ret.fields.retExpected || '');
    if (cache.get(key) === seen) return;
    let found = fkFind_(ret.id, 'itemId') || fkFind_(ret.id);
    if (ret.gone) {
      if (found) fkPatch_(found.name, { retType: '', retState: ret.state });
    } else if (found) {
      const changes = ret.fields;
      changes.retType = ret.type;
      // An old order whose parcel is still coming: count it when it arrives.
      if (!ret.arrived && found.history) {
        changes.createdAt = new Date();
        changes.history = false;
      }
      // Stock comes back only when the parcel has reached you.
      if (ret.arrived && FK_RANK[found.status] < 5) {
        changes.status = ret.type === 'Courier Return' ? 'RTO' : 'Customer return';
        returned++;
      }
      // Still on the way says Flipkart, and nobody has scanned it here.
      if (!ret.arrived && !found.received &&
          (found.status === 'RTO' || found.status === 'Customer return')) {
        changes.status = ret.type === 'Courier Return' ? 'Shipped' : 'Delivered';
      }
      fkPatch_(found.name, changes);
    } else if (!ret.arrived) {
      fkAddReturn_(account, token, ret); // an order older than the app has
    }
    cache.put(key, seen, 21600);
  });
  try { fkMatchReturns_(account, byItem); } catch (e) { console.error(account + ' return match: ' + e.message); }
  return returned;
}

/** Notes on the account what differs from Flipkart; the app warns on Home. */
function fkNoteMatch_(account, field, ids, what) {
  const note = {};
  note[field] = ids.length
    ? ids.length + ' ' + what + ': ' + ids.slice(0, 5).join(', ') : '';
  if (ids.length) console.warn(account + ' ' + note[field]);
  fkPatch_('projects/' + FK_PROJECT + '/databases/(default)/documents/syncStatus/' +
    account.replace(/\//g, '-'), note);
}

function fkMatchOrders_(account, items) {
  const panel = {}, app = {};
  Object.keys(items).forEach(function (k) {
    const x = items[k];
    if (x.status === 'Pending' || x.status === 'Ready to ship') panel[x.orderId] = true;
  });
  ['Pending', 'Ready to ship'].forEach(function (status) {
    azQuery_('orders', ['status', 'EQUAL', status]).forEach(function (o) {
      if (o.account === account && o.shipmentId) app[o.orderId] = true;
    });
  });
  const differ = Object.keys(app).filter(function (id) { return !panel[id]; })
    .concat(Object.keys(panel).filter(function (id) { return !app[id]; }));
  fkNoteMatch_(account, 'mismatch', differ, 'open orders differ');
}

/** A parcel Flipkart says is still coming must be an open return here. */
function fkMatchReturns_(account, byItem) {
  let mine = [];
  ['Courier Return', 'Customer Return'].forEach(function (type) {
    mine = mine.concat(azQuery_('orders', ['retType', 'EQUAL', type])
      .filter(function (o) { return o.account === account; }));
  });
  const differ = [];
  Object.keys(byItem).forEach(function (id) {
    const ret = byItem[id];
    if (ret.arrived || ret.gone) return;
    // The same item first: another item of the order may already be in.
    let same = mine.filter(function (m) { return m.itemId === id; });
    if (!same.length) {
      same = mine.filter(function (m) { return !m.itemId && m.orderId === ret.orderId; });
    }
    if (!same.some(function (m) { return !m.received; })) differ.push(ret.orderId);
  });
  fkNoteMatch_(account, 'retMismatch', differ, 'returns differ');
}

/** Saves the order of a return that is on its way but was never synced. */
function fkAddReturn_(account, token, ret) {
  let item = {};
  try {
    const res = fkCall_(token, FK_HOST + '/sellers/v3/shipments?orderItemIds=' + encodeURIComponent(ret.id));
    (res.shipments || []).forEach(function (s) {
      (s.orderItems || []).forEach(function (it) {
        if (String(it.orderItemId) === ret.id) item = it;
      });
    });
  } catch (e) {
    console.error('Return ' + ret.orderId + ': ' + e.message);
  }
  const price = item.priceComponents || {};
  const sku = String(item.sku || '');
  const doc = {
    orderId: ret.orderId, itemId: ret.id, account: account, sku: sku,
    title: String(item.title || ''), qty: ret.qty,
    amount: Number(price.sellingPrice || price.totalPrice) || null,
    date: ret.date, status: ret.type === 'Courier Return' ? 'Shipped' : 'Delivered',
    // It left before the app counted it, so stock is added when it comes back.
    stockMove: 'out', retType: ret.type, notes: '', createdAt: new Date(),
  };
  Object.keys(ret.fields).forEach(function (k) { doc[k] = ret.fields[k]; });
  const docId = encodeURIComponent(account + '|' + (ret.orderId + '|' + sku).toLowerCase());
  try {
    fkDb_(FK_DOCS + '/orders?documentId=' + encodeURIComponent(docId), 'post', { fields: fkFields_(doc) });
  } catch (e) {
    console.error('Return ' + ret.orderId + ' not saved: ' + e.message);
  }
}

/* ---------- Firestore (the app's database) ---------- */

function fkDb_(url, method, body) {
  const opts = {
    method: method, muteHttpExceptions: true,
    headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken(), 'x-goog-user-project': FK_PROJECT },
  };
  if (body) {
    opts.contentType = 'application/json';
    opts.payload = JSON.stringify(body);
  }
  const r = UrlFetchApp.fetch(url, opts);
  if (r.getResponseCode() !== 200) {
    throw new Error('Database ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 300));
  }
  return JSON.parse(r.getContentText());
}

/** False for the half copies an earlier fault left: no account, SKU or saved date. */
function fkReal_(doc) {
  const f = doc && doc.fields;
  return Boolean(f && (f.account || f.sku || f.createdAt));
}

/** The order with this id, however it was added (sync or file upload). */
function fkFind_(orderId, field) {
  const res = fkDb_(FK_DOCS + ':runQuery', 'post', { structuredQuery: {
    from: [{ collectionId: 'orders' }],
    where: { fieldFilter: { field: { fieldPath: field || 'orderId' }, op: 'EQUAL', value: { stringValue: orderId } } },
    limit: 10,
  } });
  const doc = res.map(function (r) { return r.document; }).filter(fkReal_)[0];
  if (!doc) return null;
  const status = doc.fields.status ? doc.fields.status.stringValue : 'Pending';
  const received = (doc.fields.received || {}).stringValue || '';
  const history = (doc.fields.history || {}).booleanValue === true;
  return { name: doc.name, status: status, received: received, history: history };
}

function fkValue_(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  return { stringValue: String(v) };
}

function fkFields_(o) {
  const f = {};
  Object.keys(o).forEach(function (k) { f[k] = fkValue_(o[k]); });
  return f;
}

/**
 * Changes only the given fields. The document name goes in the body, not in the
 * address: names hold spaces and "|", which an address refuses.
 */
function fkPatch_(name, changes) {
  fkDb_(FK_DOCS + ':commit', 'post', { writes: [{
    update: { name: name, fields: fkFields_(changes) },
    updateMask: { fieldPaths: Object.keys(changes) },
  }] });
}

/** Adds the account to the app when it is not there yet. */
function fkEnsureAccount_(name) {
  const res = fkDb_(FK_DOCS + ':runQuery', 'post', { structuredQuery: {
    from: [{ collectionId: 'accounts' }],
    where: { fieldFilter: { field: { fieldPath: 'name' }, op: 'EQUAL', value: { stringValue: name } } },
    limit: 1,
  } });
  if (res[0] && res[0].document) return;
  fkDb_(FK_DOCS + '/accounts', 'post', { fields: fkFields_({ name: name, order: 100 }) });
}

/**
 * Brings the last 3 months of finished Flipkart orders in, ten days at a run,
 * so old orders and returns can be searched. They never touch stock.
 */
/**
 * The app's "Ready to ship" orders of this account that no list mentioned,
 * looked up by order ID, so dispatched ones leave the manifest.
 */
function fkLeft_(token, account, items) {
  const listed = {};
  Object.keys(items).forEach(function (k) { listed[items[k].orderId] = true; });
  const ids = [], have = {}; // only lines the app has: nothing new is added here
  fkDb_(FK_DOCS + ':runQuery', 'post', { structuredQuery: {
    from: [{ collectionId: 'orders' }],
    where: { fieldFilter: { field: { fieldPath: 'status' }, op: 'EQUAL', value: { stringValue: 'Ready to ship' } } },
    limit: 500,
  } }).filter(function (r) { return fkReal_(r.document); }).forEach(function (r) {
    const f = r.document.fields || {};
    const id = (f.orderId || {}).stringValue || '';
    if ((f.account || {}).stringValue === account && /^OD\d+$/.test(id) &&
        !listed[id]) {
      have[id + '|' + String((f.sku || {}).stringValue || '').toLowerCase()] = true;
      if (ids.indexOf(id) < 0) ids.push(id);
    }
  });
  const out = [], said = {}; // what Flipkart calls them, for the log
  for (let i = 0; i < ids.length && i < 100; i += 20) {
    const res = fkCall_(token, FK_HOST + '/sellers/v3/shipments?orderIds=' + ids.slice(i, i + 20).join(','));
    (res.shipments || []).forEach(function (sh) {
      (sh.orderItems || []).forEach(function (it) {
        const raw = String(it.status || '').toUpperCase();
        said[raw || 'NO STATUS'] = (said[raw || 'NO STATUS'] || 0) + 1;
        const status = raw.indexOf('RETURN') === 0 ? 'Delivered' : fkStatus_(raw);
        if (status === 'Pending' || status === 'Ready to ship') return;
        const itemId = String(it.orderItemId || it.orderId || '');
        if (!have[String(it.orderId) + '|' + String(it.sku || '').toLowerCase()]) return;
        out.push({ id: itemId, orderId: String(it.orderId || itemId), sku: String(it.sku || ''),
          qty: Number(it.quantity) || 1, status: status, shipmentId: String(sh.shipmentId || '') });
      });
    });
  }
  if (ids.length) console.log(account + ' dispatch check: ' + ids.length + ' asked, ' + out.length + ' have left ' +
    JSON.stringify(said));
  return out;
}

function fkHistory_(props, started) {
  fkConnections_(props).forEach(function (c) {
    if (Date.now() - started > 3 * 60000) return; // next run
    if (!chanOn_(c.account, 'active') || !chanOn_(c.account, 'orderSync')) return;
    const key = 'FK_HIST2' + c.n; // 2: read again, every state by itself
    const done = Number(props.getProperty(key)) || FK_DAYS;
    if (done >= FK_HISTORY_DAYS) return;
    try {
      const token = fkToken_(c.n, c.id, c.secret);
      const next = Math.min(done + 10, FK_HISTORY_DAYS);
      // One day of overlap, so nothing falls between two runs.
      const range = { from: new Date(Date.now() - next * 864e5).toISOString(),
        to: new Date(Date.now() - (done - 1) * 864e5).toISOString() };
      const list = fkGone_(token, range, c.account)
        .concat(fkShipments_(token, { type: 'cancelled', cancellationDate: range, states: ['CANCELLED'] }));
      const cache = CacheService.getScriptCache();
      let added = 0;
      for (let i = 0; i < list.length; i++) {
        if (Date.now() - started > 4 * 60000) return; // the same days again next run
        if (cache.get('fkh_' + list[i].id)) continue;
        if (fkSave_(c.account, list[i], false, true) === 'added') added++;
        cache.put('fkh_' + list[i].id, '1', 21600);
      }
      props.setProperty(key, String(next));
      console.log(c.account + ' history: ' + next + ' days, ' + added + ' added');
    } catch (e) {
      console.error(c.account + ' history: ' + e.message);
    }
  });
}

/** When an old order was placed; the app counts stock only for newer ones. */
function fkOld_(date) {
  const d = new Date(date + 'T00:00:00+05:30');
  return isNaN(d) ? new Date(0) : d;
}

/** A parcel first seen after it left long ago: the stock count already has it
 *  taken out, so it must not be taken again. */
function fkLongGone_(x) {
  return (x.status === 'Shipped' || x.status === 'Delivered') &&
    Date.now() - fkOld_(x.date) > 3 * 864e5;
}

/** [history]: only adds an order the app does not have; nothing is changed. */
function fkSave_(account, x, first, history) {
  // The order ID and sku a report upload uses, so nothing is counted twice.
  const same = fkDb_(FK_DOCS + ':runQuery', 'post', { structuredQuery: {
    from: [{ collectionId: 'orders' }],
    where: { fieldFilter: { field: { fieldPath: 'orderId' }, op: 'EQUAL', value: { stringValue: x.orderId } } },
    limit: 20,
  } }).filter(function (r) { return fkReal_(r.document); }).map(function (r) {
    const f = r.document.fields || {};
    return { name: r.document.name, status: (f.status || {}).stringValue || 'Pending',
      sku: (f.sku || {}).stringValue || '', shipment: (f.shipmentId || {}).stringValue || '',
      after: (f.dispatchAfter || {}).stringValue || '',
      hold: (f.hold || {}).stringValue || '',
      manifest: (f.manifest || {}).stringValue || '',
      left: Number((f.tDispatched || {}).integerValue) || 0 };
  }).filter(function (o) { return !o.sku || o.sku.toLowerCase() === x.sku.toLowerCase(); });
  const old = same[0];
  if (old && history) return 'same';
  if (old) {
    // Orders only move forward. The one way back: Flipkart still lists it as
    // upcoming, so it cannot be cancelled or packed, whatever the app says.
    const back = (old.status === 'Cancelled' || old.status === 'Ready to ship') && fkAhead_(x);
    if (!back && FK_RANK[x.status] <= FK_RANK[old.status]) {
      // Orders saved before these details were kept get them once.
      if ((!old.shipment && x.shipmentId) || old.after !== (x.dispatchAfter || old.after) ||
          old.hold !== (x.hold || '') || (x.rtd && !old.manifest)) {
        const extra = fkExtra_(x);
        if (old.manifest) delete extra.manifest; // keep the day it was first ready
        extra.hold = x.hold || ''; // cleared once Flipkart releases it
        fkPatch_(old.name, extra);
      }
      // A dispatch time noted late is moved back to Flipkart's; never forward.
      if (x.status === 'Shipped' && x.movedAt && old.left - x.movedAt > 600000) {
        fkPatch_(old.name, { tDispatched: x.movedAt });
      }
      return 'same';
    }
    const changes = fkExtra_(x);
    changes.status = x.status;
    changes.itemId = x.id;
    changes.hold = x.hold || '';
    if (back) Object.assign(changes, { picked: false, auto: false, picklist: '', manifest: '' });
    // Kept for a later cancel: this parcel had already left.
    if (x.status === 'Shipped') changes.left = true;
    if (FK_TIME[x.status]) {
      const moved = (x.status === 'Shipped' || x.status === 'Delivered') &&
        x.movedAt && x.movedAt <= Date.now() ? x.movedAt : 0;
      changes[FK_TIME[x.status]] = moved || Date.now();
    }
    fkPatch_(old.name, changes);
    return 'updated';
  }
  // Orders synced before were saved under the item ID: move them, never add twice.
  const before = x.id !== x.orderId && fkFind_(x.id);
  if (before && history) return 'same';
  if (before) {
    const changes = fkExtra_(x);
    changes.orderId = x.orderId;
    changes.itemId = x.id;
    if (FK_RANK[x.status] > FK_RANK[before.status]) changes.status = x.status;
    fkPatch_(before.name, changes);
    return 'updated';
  }
  const doc = {
    orderId: x.orderId, itemId: x.id, account: account, sku: x.sku, qty: x.qty,
    amount: x.amount, date: x.date, status: x.status, notes: '', createdAt: new Date(),
  };
  Object.assign(doc, fkExtra_(x));
  // On the very first run, parcels that already left must not be taken from stock
  // again; the same for an old one that only shows up now.
  if ((first && (x.status === 'Shipped' || x.status === 'Delivered')) || fkLongGone_(x)) doc.stockMove = 'out';
  if (x.status === 'Cancelled') doc.stockMove = 'skip';
  if (history) {
    doc.history = true;
    doc.createdAt = fkOld_(x.date);
    if (x.status !== 'Cancelled') doc.stockMove = 'out';
  }
  const docId = encodeURIComponent(account + '|' + (x.orderId + '|' + x.sku).toLowerCase());
  fkDb_(FK_DOCS + '/orders?documentId=' + encodeURIComponent(docId), 'post', { fields: fkFields_(doc) });
  return 'added';
}

/* ---------- Moving to Cloud Functions ---------- */

/** A summary in the same design as every other SellOrganise email. */
function sendSummary_(to, subject, body) {
  const title = String(subject).replace(/^SellOrganise /, '').replace(/^./, function (c) { return c.toUpperCase(); });
  const auto = /auto process/i.test(subject);
  const counts = [], rest = [];
  String(body).split('\n').forEach(function (line) {
    const m = auto && line.match(/^(\d+) (shipments ready to dispatch|labels ready to download)$/);
    if (m) counts.push([m[1], m[2].replace(/^./, function (c) { return c.toUpperCase(); })]);
    else if (line.trim()) rest.push(line);
  });
  const html = (counts.length ? stats_(counts) : '') +
    (rest.length ? lines_(rest.join('\n')) : '') +
    (auto ? button_(LABELS_URL, 'Download labels') +
      p_('The button opens Label Generation. Sign in if asked.') : '');
  mail_({ to: to, subject: subject,
    text: body + (auto ? '\n\nDownload labels: ' + LABELS_URL : ''),
    htmlBody: page_(String(body).split('\n')[0], title, html) });
}

/** Sends the summary emails the cloud sync left, each one once. */
function sendOutbox_() {
  const res = fkDb_(FK_DOCS + '/_server/state/outbox?pageSize=10', 'get');
  (res.documents || []).forEach(function (d) {
    const f = d.fields || {};
    const get = function (k) { return f[k] ? String(f[k].stringValue || '') : ''; };
    const url = 'https://firestore.googleapis.com/v1/' + d.name;
    try {
      sendSummary_(get('to'), get('subject'), get('body'));
    } catch (e) {
      console.error('Summary email: ' + e.message);
      // A wrong address is dropped; a full daily limit is tried again later.
      if (MailApp.getRemainingDailyQuota() < 1) return;
    }
    fkDb_(url, 'delete');
  });
}

/**
 * Run once from the Apps Script editor when moving to Cloud Functions: copies
 * the Script Properties (marketplace keys, sync marks) into the database, at a
 * path the app cannot read. Nothing is shown or logged, and the properties
 * stay here too, so going back needs no typing.
 */
function moveToCloud() {
  const all = PropertiesService.getScriptProperties().getProperties();
  const fields = {};
  delete all.CLOUD;
  Object.keys(all).forEach(function (k) { fields[k] = { stringValue: all[k] }; });
  const r = UrlFetchApp.fetch('https://firestore.googleapis.com/v1/projects/sellorganise-6878f' +
    '/databases/(default)/documents/_server/state/private/props', {
    method: 'patch', contentType: 'application/json', muteHttpExceptions: true,
    headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken(), 'x-goog-user-project': 'sellorganise-6878f' },
    payload: JSON.stringify({ fields: fields }),
  });
  if (r.getResponseCode() !== 200) throw new Error('Not copied: ' + r.getResponseCode());
  PropertiesService.getScriptProperties().setProperty('CLOUD', '1'); // this script stops syncing
  console.log('Copied ' + Object.keys(all).length + ' settings.');
}

/** Going back to Apps Script: switch the cloud sync off first. */
function moveBack() {
  PropertiesService.getScriptProperties().deleteProperty('CLOUD');
}
