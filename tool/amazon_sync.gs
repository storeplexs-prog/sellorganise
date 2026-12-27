/**
 * SellOrganise - Amazon India order sync (SP-API, Orders v2026-01-01).
 * Same Apps Script project as flipkart_sync.gs, whose helpers it uses.
 * Keys come from the app's API page (portal "Amazon") and stay in the
 * script's private properties. Stock is sent to Amazon only for accounts where
 * "Stock update" is switched on in the app (settings/amazonStock_<account>).
 * Only orders you ship yourself are taken; FBA stock is not in your store.
 */
const AZ_HOST = 'https://sellingpartnerapi-eu.amazon.com'; // serves India
const AZ_MARKET = 'A21TJRUUN4KGV'; // Amazon.in
const AZ_DAYS = 10;

function amazonSync() {
  const props = PropertiesService.getScriptProperties();
  const started = Date.now();
  apiAll_(props).forEach(function (c) {
    if (c.portal !== 'Amazon' || !chanOn_(c.account, 'active')) return;
    try {
      if (chanOn_(c.account, 'orderSync')) azAccount_(props, c, started);
      fkReport_(c.account, true, '');
      if (chanOn_(c.account, 'inventorySync')) azStockAccount_(c, started);
    } catch (e) {
      console.error(c.account + ': ' + e.message);
      fkReport_(c.account, false, e.message);
    }
  });
}

function azToken_(c) {
  const cache = CacheService.getScriptCache();
  const saved = cache.get('az_token' + c.key);
  if (saved) return saved;
  const r = UrlFetchApp.fetch('https://api.amazon.com/auth/o2/token', {
    method: 'post', muteHttpExceptions: true,
    payload: { grant_type: 'refresh_token', refresh_token: c.fields.refreshToken,
      client_id: c.fields.clientId, client_secret: c.fields.clientSecret },
  });
  if (r.getResponseCode() !== 200) {
    throw new Error('Amazon login failed (' + r.getResponseCode() + '). Check the three keys.');
  }
  const token = JSON.parse(r.getContentText()).access_token;
  cache.put('az_token' + c.key, token, 3000); // lasts one hour
  return token;
}

/** Orders changed after [from], one page at a time. */
function azOrders_(token, from, pageToken) {
  let url = AZ_HOST + '/orders/2026-01-01/orders?marketplaceIds=' + AZ_MARKET +
    '&fulfilledBy=MERCHANT&includedData=FULFILLMENT,PROCEEDS&maxResultsPerPage=100' +
    '&lastUpdatedAfter=' + encodeURIComponent(from);
  if (pageToken) url += '&paginationToken=' + encodeURIComponent(pageToken);
  const opts = { headers: { 'x-amz-access-token': token }, muteHttpExceptions: true };
  // Address, payment and parcel details; without them if Amazon refuses.
  let r = UrlFetchApp.fetch(url.replace('PROCEEDS', 'PROCEEDS,RECIPIENT,PAYMENT,PACKAGES'), opts);
  if (r.getResponseCode() === 403 || r.getResponseCode() === 400) r = UrlFetchApp.fetch(url, opts);
  if (r.getResponseCode() !== 200) {
    throw new Error('Amazon ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 300));
  }
  return JSON.parse(r.getContentText() || '{}');
}

/** Null = leave it: the buyer has not finished paying yet. */
function azStatus_(s) {
  if (s === 'UNSHIPPED' || s === 'PARTIALLY_SHIPPED') return 'Pending';
  if (s === 'SHIPPED') return 'Shipped';
  if (s === 'CANCELLED' || s === 'UNFULFILLABLE') return 'Cancelled';
  return null;
}

/** Order details the app shows, without the empty values. */
function azExtra_(order, itemId) {
  const out = {};
  const put = function (name, value) { if (value) out[name] = String(value); };
  const by = ((order.fulfillment || {}).shipByWindow || {}).latestDateTime;
  const to = (order.recipient || {}).deliveryAddress || {};
  const paid = ((order.payment || {}).paymentExecutions || [])[0] || {};
  const parcel = (order.packages || [])[0] || {};
  put('itemId', itemId);
  put('shipBy', fkIst_(by, 'yyyy-MM-dd'));
  put('shipByAt', fkIst_(by, 'yyyy-MM-dd HH:mm'));
  put('payment', paid.paymentMethod);
  put('customer', (order.buyer || {}).buyerName);
  put('city', to.city);
  put('state', to.stateOrRegion);
  put('pincode', to.postalCode);
  put('shipmentId', parcel.packageReferenceId);
  put('courier', parcel.carrier);
  put('tracking', parcel.trackingNumber);
  return out;
}

/** One line per SKU of an order. */
function azLines_(order) {
  const status = azStatus_((order.fulfillment || {}).fulfillmentStatus);
  if (!status) return [];
  const lines = {};
  (order.orderItems || []).forEach(function (it) {
    const sku = String((it.product || {}).sellerSku || '').trim();
    const total = (it.proceeds || {}).proceedsTotal;
    const l = lines[sku] || (lines[sku] = { id: order.orderId, sku: sku, qty: 0, amount: null,
      date: String(order.createdTime || new Date().toISOString()).slice(0, 10), status: status,
      extra: azExtra_(order, it.orderItemId) });
    l.qty += Number(it.quantityOrdered) || 1;
    if (total) l.amount = (l.amount || 0) + Number(total.amount);
  });
  return Object.keys(lines).map(function (k) { return lines[k]; });
}

/** Orders already in the app with this id (synced or uploaded). */
function azFind_(orderId) {
  const res = fkDb_(FK_DOCS + ':runQuery', 'post', { structuredQuery: {
    from: [{ collectionId: 'orders' }],
    where: { fieldFilter: { field: { fieldPath: 'orderId' }, op: 'EQUAL', value: { stringValue: orderId } } },
    limit: 50,
  } });
  return res.filter(function (x) { return fkReal_(x.document); }).map(function (x) {
    const f = x.document.fields;
    return { name: x.document.name,
      sku: f.sku ? String(f.sku.stringValue || '') : '',
      status: f.status ? f.status.stringValue : 'Pending', fields: f };
  });
}

function azSave_(account, x, first, history) {
  const old = azFind_(x.id).filter(function (o) {
    return !o.sku || o.sku.toLowerCase() === x.sku.toLowerCase();
  })[0];
  if (old && history) return 'same';
  if (old) {
    const changes = {};
    Object.keys(x.extra).forEach(function (k) {
      if (((old.fields[k] || {}).stringValue || '') !== x.extra[k]) changes[k] = x.extra[k];
    });
    const forward = FK_RANK[x.status] > FK_RANK[old.status]; // only forward
    if (forward) changes.status = x.status;
    // Kept for a later cancel: this parcel was already made up.
    if (x.status === 'Ready to ship' || x.status === 'Shipped') changes.packed = true;
    if (!Object.keys(changes).length) return 'same';
    fkPatch_(old.name, changes);
    return 'updated';
  }
  const doc = {
    orderId: x.id, account: account, sku: x.sku, qty: x.qty, amount: x.amount,
    date: x.date, status: x.status, notes: '', createdAt: new Date(),
  };
  Object.keys(x.extra).forEach(function (k) { doc[k] = x.extra[k]; });
  // First run: parcels that already left must not be taken from stock again.
  if (first && x.status === 'Shipped') doc.stockMove = 'out';
  if (x.status === 'Cancelled') doc.stockMove = 'skip';
  if (history) {
    doc.history = true;
    doc.createdAt = fkOld_(x.date);
    if (x.status !== 'Cancelled') doc.stockMove = 'out';
  }
  // The same id a report upload uses, so nothing is counted twice.
  const docId = encodeURIComponent(account + '|' + (x.id + '|' + x.sku).toLowerCase());
  fkDb_(FK_DOCS + '/orders?documentId=' + encodeURIComponent(docId), 'post', { fields: fkFields_(doc) });
  return 'added';
}

function azAccount_(props, c, started) {
  const token = azToken_(c);
  const flag = 'AZ_STARTED_' + c.key;
  const first = !props.getProperty(flag);
  if (first) fkEnsureAccount_(c.account);
  const from = new Date(Date.now() - AZ_DAYS * 864e5).toISOString();
  const cache = CacheService.getScriptCache();
  let page = null, added = 0, updated = 0;
  for (let i = 0; i < 50; i++) {
    const res = azOrders_(token, from, page);
    const orders = res.orders || [];
    for (let j = 0; j < orders.length; j++) {
      if (Date.now() - started > 4.5 * 60000) return; // go on next run
      azLines_(orders[j]).forEach(function (x) {
        const key = 'az3_' + x.id + '|' + x.sku;
        const seen = x.status + JSON.stringify(x.extra);
        if (cache.get(key) === seen.slice(0, 1000)) return;
        const r = azSave_(c.account, x, first);
        if (r === 'added') added++;
        if (r === 'updated') updated++;
        cache.put(key, seen.slice(0, 1000), 21600);
      });
    }
    page = (res.pagination || {}).nextToken;
    if (!page) break;
  }
  if (first) props.setProperty(flag, new Date().toISOString());
  console.log(c.account + ': ' + added + ' new, ' + updated + ' updated');
}

/** The last 3 months of finished Amazon orders, once; a few pages at a run. */
function azHistory_(props, started) {
  apiAll_(props).forEach(function (c) {
    if (c.portal !== 'Amazon' || Date.now() - started > 3 * 60000) return;
    if (!chanOn_(c.account, 'active') || !chanOn_(c.account, 'orderSync')) return;
    const key = 'AZ_HIST_' + c.key;
    const saved = JSON.parse(props.getProperty(key) || '{}');
    if (saved.done) return;
    try {
      const token = azToken_(c);
      const from = saved.from || new Date(Date.now() - FK_HISTORY_DAYS * 864e5).toISOString();
      const cache = CacheService.getScriptCache();
      let page = saved.page || null, added = 0;
      while (Date.now() - started < 4 * 60000) {
        const res = azOrders_(token, from, page);
        const orders = res.orders || [];
        for (let j = 0; j < orders.length; j++) {
          if (Date.now() - started > 4.5 * 60000) return; // this page again next run
          azLines_(orders[j]).forEach(function (x) {
            if (x.status === 'Pending' || cache.get('azh_' + x.id + x.sku)) return;
            if (azSave_(c.account, x, false, true) === 'added') added++;
            cache.put('azh_' + x.id + x.sku, '1', 21600);
          });
        }
        page = (res.pagination || {}).nextToken || null;
        props.setProperty(key, JSON.stringify(page ? { from: from, page: page } : { done: true }));
        if (!page) break;
      }
      console.log(c.account + ' history: ' + added + ' added');
    } catch (e) {
      console.error(c.account + ' history: ' + e.message);
      props.deleteProperty(key); // a page mark that expired: from the start
    }
  });
}

// ---------- Stock: app -> Amazon ----------

/** A Firestore value as plain JS. */
function azValue_(v) {
  if (!v) return null;
  if ('stringValue' in v) return v.stringValue;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return v.doubleValue;
  if ('booleanValue' in v) return v.booleanValue;
  if ('mapValue' in v) return azPlain_(v.mapValue.fields || {});
  return null;
}

function azPlain_(fields) {
  const o = {};
  Object.keys(fields).forEach(function (k) { o[k] = azValue_(fields[k]); });
  return o;
}

function azQuery_(collection, where) {
  const q = { from: [{ collectionId: collection }] };
  if (where) q.where = { fieldFilter: { field: { fieldPath: where[0] }, op: where[1], value: fkValue_(where[2]) } };
  return fkDb_(FK_DOCS + ':runQuery', 'post', { structuredQuery: q })
    .filter(function (x) { return x.document; })
    .map(function (x) {
      const o = azPlain_(x.document.fields || {});
      o._id = decodeURIComponent(x.document.name.split('/').pop());
      o._name = x.document.name; // the exact name, for writing back
      return o;
    });
}

// The free database allows 50,000 reads a day, and the app asks for a sync
// every 30 seconds: what a run has read once is not read again.
let azSettings_ = null;
const azMemo_ = {};

/** The settings, kept for a minute between runs. */
function azSettingsAll_() {
  if (azSettings_) return azSettings_;
  const cache = CacheService.getScriptCache();
  const kept = cache.get('settingsAll');
  if (kept) return (azSettings_ = JSON.parse(kept));
  azSettings_ = azQuery_('settings');
  try { cache.put('settingsAll', JSON.stringify(azSettings_), 60); } catch (e) { /* too big */ }
  return azSettings_;
}

/** What the stock sum needs, read once for all accounts until something moves. */
function azStockData_(stamp) {
  if (azMemo_.stamp !== stamp) {
    azMemo_.stamp = stamp;
    azMemo_.links = azQuery_('listingMap');
    azMemo_.masters = azQuery_('masterSkus');
    azMemo_.jobs = azQuery_('kitJobs', ['status', 'EQUAL', 'Open']);
    azMemo_.orders = azQuery_('orders', ['createdAt', 'GREATER_THAN', new Date(Date.now() - 30 * 864e5)]);
  }
  return azMemo_;
}

/** The switch for one account, or null when it is off. */
function azStockSetting_(account) {
  const id = 'amazonStock_' + account.replace(/\//g, '-');
  const found = azSettingsAll_().filter(function (d) { return d._id === id; })[0];
  return found && found.on === true ? found : null;
}

/**
 * What can be sold of each master SKU, the same way the app counts it, less
 * the orders whose pieces are not yet taken from stock. Null = never counted.
 */
function azSellable_(masters, jobs, orders, links) {
  const all = {}, lower = {};
  masters.forEach(function (m) {
    const code = String(m.code || m._id);
    const parts = {};
    Object.keys(m.parts || {}).forEach(function (k) { if (Number(m.parts[k]) > 0) parts[k] = Number(m.parts[k]); });
    const shelves = Object.keys(m.inv || {});
    all[code] = {
      parts: parts, kit: m.kit === true, counted: shelves.length > 0,
      good: shelves.reduce(function (a, k) { return a + Number((m.inv[k] || {}).good || 0); }, 0),
    };
    lower[code.toLowerCase()] = code;
  });
  const held = {};
  function hold(code, qty) { held[code] = (held[code] || 0) + qty; }
  function holdParts(code, qty) {
    const m = all[code];
    if (m) Object.keys(m.parts).forEach(function (p) { hold(p, m.parts[p] * qty); });
  }
  jobs.forEach(function (j) { holdParts(j.code, Number(j.qty) || 0); });
  const gone = { 'Cancelled': 1, 'RTO': 1, 'Customer return': 1 };
  orders.forEach(function (o) {
    if (o.stockMove === 'out' || o.stockMove === 'skip' || gone[o.status]) return;
    const sku = String(o.sku || '').trim().toLowerCase();
    const code = o.stockCode || links[(o.account + '|' + sku).toLowerCase()] || lower[sku];
    const m = all[code];
    if (!m) return;
    const qty = Number(o.qty) > 0 ? Number(o.qty) : 1;
    if (Object.keys(m.parts).length && !m.kit) holdParts(code, qty);
    else hold(code, qty);
  });
  function free(code) { return all[code].good - (held[code] || 0); }
  return function (code) {
    const m = all[code];
    if (!m) return null;
    const parts = Object.keys(m.parts);
    let n = null;
    if (!parts.length) {
      if (m.counted) n = free(code);
    } else {
      let can = null;
      const known = parts.every(function (p) {
        if (!all[p] || !all[p].counted) return false;
        const c = Math.max(0, Math.floor(free(p) / m.parts[p]));
        if (can === null || c < can) can = c;
        return true;
      });
      if (known) n = m.good - (held[code] || 0) + can;
      else if (m.counted) n = free(code);
    }
    return n === null ? null : Math.max(0, Math.floor(n));
  };
}

function azListing_(token, method, sellerId, sku, query, body) {
  const url = AZ_HOST + '/listings/2021-08-01/items/' + encodeURIComponent(sellerId) + '/' +
    encodeURIComponent(sku) + '?marketplaceIds=' + AZ_MARKET + query;
  const opts = { method: method, headers: { 'x-amz-access-token': token }, muteHttpExceptions: true };
  if (body) {
    opts.contentType = 'application/json';
    opts.payload = JSON.stringify(body);
  }
  const r = UrlFetchApp.fetch(url, opts);
  Utilities.sleep(250); // five calls a second at most
  if (r.getResponseCode() !== 200) {
    throw new Error('Amazon ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 200));
  }
  return JSON.parse(r.getContentText() || '{}');
}

/** Every listing of one Amazon account (SKU and name), for "Sync listing". */
function azListings_(props, req) {
  const c = apiAll_(props).filter(function (x) {
    return x.portal === 'Amazon' && x.account === req.account;
  })[0];
  if (!c) return { ok: false, error: 'No Amazon API is added for ' + req.account + '.' };
  try {
    const token = azToken_(c);
    const list = [];
    let page = '';
    for (let i = 0; i < 50; i++) { // Amazon gives 1,000 at most
      const url = AZ_HOST + '/listings/2021-08-01/items/' + encodeURIComponent(c.fields.sellerId) +
        '?marketplaceIds=' + AZ_MARKET + '&includedData=summaries&pageSize=20' +
        (page ? '&pageToken=' + encodeURIComponent(page) : '');
      const r = UrlFetchApp.fetch(url, { headers: { 'x-amz-access-token': token }, muteHttpExceptions: true });
      if (r.getResponseCode() !== 200) {
        throw new Error('Amazon ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 200));
      }
      const res = JSON.parse(r.getContentText() || '{}');
      (res.items || []).forEach(function (it) {
        list.push({ sku: it.sku, title: String(((it.summaries || [])[0] || {}).itemName || '') });
      });
      page = (res.pagination || {}).nextToken || '';
      if (!page) break;
      Utilities.sleep(250);
    }
    return { ok: true, list: list };
  } catch (e) {
    return { ok: false, error: e.message };
  }
}

/** Sets one SKU's quantity. 'fba' and 'same' change nothing. */
function azSetQty_(token, sellerId, sku, qty) {
  const item = azListing_(token, 'get', sellerId, sku, '&includedData=attributes,fulfillmentAvailability');
  const now = (item.fulfillmentAvailability || []).filter(function (a) {
    return a.fulfillmentChannelCode === 'DEFAULT';
  })[0];
  // No self-ship stock on the listing means FBA (or unknown): never touch it.
  if (!now) return 'fba';
  if (Number(now.quantity) === qty) return 'same';
  const old = ((item.attributes || {}).fulfillment_availability || []).filter(function (a) {
    return a.fulfillment_channel_code === 'DEFAULT';
  })[0] || { fulfillment_channel_code: 'DEFAULT' };
  const value = Object.assign({}, old, { quantity: qty }); // keeps handling time
  const res = azListing_(token, 'patch', sellerId, sku, '', {
    productType: 'PRODUCT',
    patches: [{ op: 'replace', path: '/attributes/fulfillment_availability', value: [value] }],
  });
  if (res.status !== 'ACCEPTED') {
    throw new Error((res.issues || []).map(function (i) { return i.message; }).join(' ') || 'Amazon refused the change');
  }
  return 'updated';
}

/** Name of the newest document, a one-read way to see that something changed. */
function azNewest_(collection, field) {
  const res = fkDb_(FK_DOCS + ':runQuery', 'post', { structuredQuery: {
    from: [{ collectionId: collection }],
    orderBy: [{ field: { fieldPath: field }, direction: 'DESCENDING' }],
    limit: 1,
  } });
  return res[0] && res[0].document ? res[0].document.name : '';
}

/** Runs on every sync, but reads all the stock only after a change, or hourly. */
function azStockAccount_(c, started) {
  const cache = CacheService.getScriptCache();
  try {
    const set = azStockSetting_(c.account);
    if (!set) return;
    const first = azSettingsAll_().filter(function (d) { return d._id === 'priority'; })[0];
    const stamp = [JSON.stringify(first || {}), set.skus || '', azNewest_('stockMoves', 'at'), azNewest_('orders', 'createdAt')].join('|');
    if (cache.get('azStamp' + c.key) === stamp) return;
    const wanted = String(set.skus || '').split(/[\n,]+/).map(function (x) {
      return x.trim().toLowerCase();
    }).filter(String);
    const data = azStockData_(stamp.split('|').slice(-2).join('|'));
    const links = {}, mine = [];
    data.links.forEach(function (l) {
      if (!l.master || !l.sku) return;
      links[(l.account + '|' + l.sku).toLowerCase()] = l.master;
      if (l.account === c.account &&
          (!wanted.length || wanted.indexOf(String(l.sku).toLowerCase()) >= 0)) mine.push(l);
    });
    const sellable = azSellable_(data.masters, data.jobs, data.orders, links);
    const token = azToken_(c);
    let updated = 0, noStock = 0, fba = 0, failed = 0, why = '', done = true;
    for (let i = 0; i < mine.length; i++) {
      if (Date.now() - started > 5 * 60000) { done = false; break; } // the rest next time
      const sku = String(mine[i].sku);
      let qty = sellable(mine[i].master);
      if (qty === null) { noStock++; continue; }
      // Stock priority: little stock goes only to the chosen accounts.
      if (first && first.on && (first.accounts || []).length &&
          qty <= Number(first.below || 0) && first.accounts.indexOf(c.account) < 0) qty = 0;
      const key = 'azq_' + c.key + sku;
      if (cache.get(key) === String(qty)) continue;
      try {
        const r = azSetQty_(token, c.fields.sellerId, sku, qty);
        if (r === 'fba') fba++;
        if (r === 'updated') updated++;
        cache.put(key, String(qty), 3600);
      } catch (e) {
        failed++;
        why = sku + ': ' + e.message;
        console.error(c.account + ' stock ' + why);
      }
    }
    let note = 'Stock: ' + mine.length + ' SKUs, ' + updated + ' updated';
    if (noStock) note += ', ' + noStock + ' without stock';
    if (fba) note += ', ' + fba + ' FBA skipped';
    if (failed) note += ', ' + failed + ' failed (' + why + ')';
    azStockNote_(c.account, note);
    // A refused SKU is tried again later, not on every run.
    if (done) cache.put('azStamp' + c.key, stamp, failed ? 900 : 3600);
  } catch (e) {
    console.error(c.account + ' stock: ' + e.message);
    azStockNote_(c.account, 'Stock update failed: ' + e.message);
  }
}

function azStockNote_(account, note) {
  try {
    fkPatch_('projects/' + FK_PROJECT + '/databases/(default)/documents/syncStatus/' +
      account.replace(/\//g, '-'), { stockNote: note.slice(0, 200), stockAt: new Date() });
  } catch (e) {
    console.error('Stock note not saved: ' + e.message);
  }
}
