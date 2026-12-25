/**
 * SellOrganise - Amazon India order sync (SP-API, Orders v2026-01-01).
 * Same Apps Script project as flipkart_sync.gs, whose helpers it uses.
 * Keys come from the app's API page (portal "Amazon") and stay in the
 * script's private properties. It only reads from Amazon.
 * Only orders you ship yourself are taken; FBA stock is not in your store.
 */
const AZ_HOST = 'https://sellingpartnerapi-eu.amazon.com'; // serves India
const AZ_MARKET = 'A21TJRUUN4KGV'; // Amazon.in
const AZ_DAYS = 10;

function amazonSync() {
  const props = PropertiesService.getScriptProperties();
  const started = Date.now();
  apiAll_(props).forEach(function (c) {
    if (c.portal !== 'Amazon') return;
    try {
      azAccount_(props, c, started);
      fkReport_(c.account, true, '');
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
  const r = UrlFetchApp.fetch(url, { headers: { 'x-amz-access-token': token }, muteHttpExceptions: true });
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

/** One line per SKU of an order. */
function azLines_(order) {
  const status = azStatus_((order.fulfillment || {}).fulfillmentStatus);
  if (!status) return [];
  const lines = {};
  (order.orderItems || []).forEach(function (it) {
    const sku = String((it.product || {}).sellerSku || '').trim();
    const total = (it.proceeds || {}).proceedsTotal;
    const l = lines[sku] || (lines[sku] = { id: order.orderId, sku: sku, qty: 0, amount: null,
      date: String(order.createdTime || new Date().toISOString()).slice(0, 10), status: status });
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
  return res.filter(function (x) { return x.document; }).map(function (x) {
    const f = x.document.fields;
    return { name: x.document.name,
      sku: f.sku ? String(f.sku.stringValue || '') : '',
      status: f.status ? f.status.stringValue : 'Pending' };
  });
}

function azSave_(account, x, first) {
  const old = azFind_(x.id).filter(function (o) {
    return !o.sku || o.sku.toLowerCase() === x.sku.toLowerCase();
  })[0];
  if (old) {
    if (FK_RANK[x.status] <= FK_RANK[old.status]) return 'same'; // only forward
    fkPatch_(old.name, { status: x.status });
    return 'updated';
  }
  const doc = {
    orderId: x.id, account: account, sku: x.sku, qty: x.qty, amount: x.amount,
    date: x.date, status: x.status, notes: '', createdAt: new Date(),
  };
  // First run: parcels that already left must not be taken from stock again.
  if (first && x.status === 'Shipped') doc.stockMove = 'out';
  if (x.status === 'Cancelled') doc.stockMove = 'skip';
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
        const key = 'az_' + x.id + '|' + x.sku;
        if (cache.get(key) === x.status) return;
        const r = azSave_(c.account, x, first);
        if (r === 'added') added++;
        if (r === 'updated') updated++;
        cache.put(key, x.status, 21600);
      });
    }
    page = (res.pagination || {}).nextToken;
    if (!page) break;
  }
  if (first) props.setProperty(flag, new Date().toISOString());
  console.log(c.account + ': ' + added + ' new, ' + updated + ' updated');
}
