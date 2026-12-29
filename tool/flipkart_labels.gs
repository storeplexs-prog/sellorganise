/**
 * SellOrganise - Flipkart labels and stock (Google Apps Script).
 * A script file in the same project as flipkart_sync.gs and amazon_sync.gs.
 */
const FK_LABEL_DAYS = 30;

/** Buttons of the app. Only admins reach this (see apiAction_). */
function fkAction_(props, req) {
  const c = fkConnections_(props).filter(function (x) { return x.account === req.account; })[0];
  if (!c) return { ok: false, error: 'No Flipkart API is added for ' + req.account + '.' };
  try {
    const token = fkToken_(c.n, c.id, c.secret);
    let ids = (req.shipmentIds || []).map(String).filter(String).slice(0, 100);
    if (req.action === 'api_fk_ready') return fkReady_(token, c.account);
    if (req.action === 'api_fk_otc_start') return fkOtcStart_(token);
    if (req.action === 'api_fk_otc_pickup') return fkOtcPickup_(token);
    if (req.action === 'api_fk_otc_tasks') return fkOtcTasks_(token);
    if (req.action === 'api_fk_listings') {
      CacheService.getScriptCache().remove('photoSync'); // bring the pictures too
    }
    if (req.action === 'api_fk_listings') return fkListings_(token);
    if (req.action === 'api_fk_catalog') return fkCatalog_(token, (req.skus || []).map(String));
    if (req.action === 'api_fk_price') return fkPrice_(token, String(req.sku || '').trim(), req.mrp, req.price);
    if (req.action === 'api_fk_manifest') return fkManifest_(token, req);
    if (req.action === 'api_fk_cancel') return fkCancel_(token, (req.orderIds || []).map(String), String(req.reason || ''));
    if (req.action === 'api_fk_otc_end') return fkOtcEnd_(token, String(req.feId || ''), String(req.taskId || ''));
    let orders = [];
    if (!ids.length && req.orderIds) { // the app asks by order ID
      const found = fkByOrder_(token, req.orderIds.map(String),
        req.action === 'api_fk_pack' ? ['APPROVED']
          : req.action === 'api_fk_detail' ? ['APPROVED', 'PACKED', 'READY_TO_DISPATCH']
            : ['PACKED', 'READY_TO_DISPATCH']);
      ids = found.ids;
      orders = found.orders;
    }
    if (!ids.length) return { ok: false, error: 'No shipment chosen.' };
    if (req.action === 'api_fk_detail') return fkDetail_(token, ids[0]);
    if (req.action === 'api_fk_pack') {
      const res = fkPack_(token, c.account, ids);
      if (res.ok) {
        res.orderIds = orders.filter(function (o, i) { return res.done.map(String).indexOf(ids[i]) >= 0; });
      }
      return res;
    }
    if (req.action === 'api_fk_labels') {
      const res = fkLabels_(token, ids);
      res.orderIds = orders;
      return res;
    }
    if (req.action === 'api_fk_dispatch') {
      const res = fkDispatch_(token, ids);
      if (res.ok) {
        const done = res.done.map(String);
        const bad = orders.filter(function (o, i) { return done.indexOf(String(ids[i])) < 0; });
        res.orderIds = orders.filter(function (o) { return bad.indexOf(o) < 0; });
      }
      return res;
    }
    return { ok: false, error: 'Unknown action' };
  } catch (e) {
    return { ok: false, error: e.message };
  }
}

/* ---------- Return handover codes (Flipkart Returns OTC API) ---------- */

/** Pickup locations seen in this account's recent returns and orders. */
function fkLocations_(token) {
  const from = new Date(Date.now() - 45 * 864e5).toISOString();
  const found = {};
  ['courier_return', 'customer_return'].forEach(function (source) {
    try {
      const res = fkCall_(token, FK_HOST + '/sellers/v2/returns?source=' + source +
        '&createdAfter=' + encodeURIComponent(from));
      (res.returnItems || res.returns || []).forEach(function (r) {
        if (r.locationId) found[r.locationId] = true;
      });
    } catch (e) {
      console.error('Locations ' + source + ': ' + e.message);
    }
  });
  const ids = Object.keys(found);
  if (!ids.length) throw new Error('No pickup location found in the recent returns.');
  return ids.slice(0, 5);
}

/** Runs [call] for every location; "no task today" is not a failure. */
function fkEachLocation_(token, call) {
  const errors = [];
  fkLocations_(token).forEach(function (loc) {
    try {
      call(loc);
    } catch (e) {
      if (!/TRIPSHEET_TASK_NOT_FOUND/.test(e.message)) errors.push(e.message);
    }
  });
  return errors;
}

/** The "Generate Start OTC" button of Seller Hub. */
function fkOtcStart_(token) {
  const list = [];
  const errors = fkEachLocation_(token, function (loc) {
    const res = fkCall_(token, FK_HOST + '/sellers/v3/returns/otc/start/details',
      { sellerLocationId: loc, taskType: 'RETURN' });
    const all = res.otcDetails || {};
    Object.keys(all).forEach(function (id) {
      const x = all[id];
      list.push({ name: String(x.feName || id), otc: String(x.otc || ''),
        expiry: Number(x.expiryTime) || 0, partner: String(x.logisticPartner || ''), lob: String(x.lob || '') });
    });
  });
  if (!list.length && errors.length) return { ok: false, error: errors[0] };
  return { ok: true, list: list };
}

/** The code for the courier who comes to pick up new orders. */
function fkOtcPickup_(token) {
  const places = {};
  fkOpen_(token, ['APPROVED', 'PACKED', 'READY_TO_DISPATCH']).forEach(function (sh) {
    if (sh.locationId) places[sh.locationId] = true;
  });
  try {
    fkLocations_(token).forEach(function (id) { places[id] = true; });
  } catch (e) {
    console.error('Pickup locations: ' + e.message);
  }
  const list = [], errors = [];
  Object.keys(places).slice(0, 5).forEach(function (loc) {
    try {
      fkVendors_(fkCall_(token, FK_HOST + '/sellers/v3/shipments/handover/counts?locationId=' +
        encodeURIComponent(loc)), list, loc);
    } catch (e) {
      if (!/OTC_UNAVAILABLE|OTC_NOT_GENERATED/.test(e.message)) errors.push(e.message);
    }
  });
  if (!list.length && errors.length) return { ok: false, error: errors[0] };
  return { ok: true, list: list };
}

/** Flipkart's courier entries, wherever they sit in the answer. */
function fkVendors_(x, list, loc) {
  if (!x || typeof x !== 'object') return;
  if (x.vendorGroupCode) {
    const code = String((x.otc && x.otc.code) || '');
    const count = Number(x.count) || 0;
    const when = x.pickUpDate || {};
    if (code || count) {
      list.push({ name: String(x.vendorGroupCode), otc: code, count: count, locationId: String(loc || ''),
        isMps: !!x.isMps, after: String(when.after || ''), before: String(when.before || '') });
    }
    return;
  }
  Object.keys(x).forEach(function (k) { fkVendors_(x[k], list, loc); });
}

/** Flipkart's manifest PDF for one courier's parcels. */
function fkManifest_(token, req) {
  const params = { vendorGroupCode: String(req.vendor || ''), is_mps: !!req.isMps };
  if (req.locationId) params.locationId = String(req.locationId);
  if (req.isMps) params.pickupDate = { after: req.after, before: req.before };
  const r = UrlFetchApp.fetch(FK_HOST + '/sellers/v3/shipments/manifest', {
    method: 'post', contentType: 'application/json', payload: JSON.stringify({ params: params }),
    headers: { Authorization: 'Bearer ' + token, Accept: 'application/pdf' },
    muteHttpExceptions: true,
  });
  if (r.getResponseCode() !== 200) {
    return { ok: false, error: 'Flipkart ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 300) };
  }
  return { ok: true, pdf: Utilities.base64Encode(r.getContent()) };
}

/* ---------- Listings and price ---------- */

/** Every SKU of the account. */
function fkListings_(token) {
  const list = [], errors = [], started = Date.now();
  ['ACTIVE', 'INACTIVE'].forEach(function (state) {
    try {
      let page = null;
      for (let i = 0; i < 100 && Date.now() - started < 60000; i++) {
        const res = fkCall_(token, FK_HOST + '/sellers/listings/v3/search',
          { filters: { listing_status: state }, page_id: page });
        (res.listings || []).forEach(function (x) {
          if (x.sku_id) list.push({ sku: String(x.sku_id), title: '' });
        });
        page = res.next_page_id;
        if (!res.has_more || !page) break;
      }
    } catch (e) {
      errors.push(e.message);
    }
  });
  if (!list.length && errors.length) return { ok: false, error: errors[0] };
  return { ok: true, list: list };
}

/** Price and stock of every listing; [known] are SKUs the app already has. */
function fkCatalog_(token, known) {
  const found = fkListings_(token);
  const skus = [], seen = {};
  (found.list || []).map(function (x) { return x.sku; }).concat(known).forEach(function (sku) {
    const k = sku.trim();
    if (k && !seen[k.toLowerCase()]) { seen[k.toLowerCase()] = true; skus.push(k); }
  });
  const list = [], errors = found.ok ? [] : [found.error];
  const started = Date.now();
  for (let i = 0; i < skus.length && Date.now() - started < 90000; i += 10) {
    const part = skus.slice(i, i + 10);
    try {
      const got = fkCall_(token, FK_HOST + '/sellers/listings/v3/' +
        part.map(encodeURIComponent).join(',')).available || {};
      part.forEach(function (sku) {
        const x = got[sku];
        if (!x) return;
        const price = x.price || {};
        list.push({ sku: sku, title: String(x.product_title || x.product_name || x.product_id || ''),
          mrp: Number(price.mrp) || 0, price: Number(price.selling_price || price.sellingPrice) || 0,
          stock: (x.locations || []).reduce(function (a, l) { return a + (Number(l.inventory) || 0); }, 0),
          status: String(x.listing_status || '') });
      });
    } catch (e) {
      errors.push(e.message);
    }
  }
  if (!list.length && errors.length) return { ok: false, error: errors[0] };
  return { ok: true, list: list };
}

/** Shows the price of one SKU; with mrp and price it changes it. */
function fkPrice_(token, sku, mrp, price) {
  if (!sku) return { ok: false, error: 'Type the SKU.' };
  const x = (fkCall_(token, FK_HOST + '/sellers/listings/v3/' + encodeURIComponent(sku)).available || {})[sku];
  if (!x) return { ok: false, error: 'Flipkart has no listing with SKU ' + sku + '. Type it exactly, capitals too.' };
  const d = x.price || {};
  const now = { ok: true, sku: sku, title: String(x.product_title || x.product_name || x.product_id || ''),
    mrp: Number(d.mrp) || 0, price: Number(d.selling_price || d.sellingPrice) || 0 };
  if (mrp === undefined || price === undefined) return now;
  const m = Number(mrp), p = Number(price);
  if (!(m > 0 && p > 0 && p <= m && m % 1 === 0 && p % 1 === 0)) {
    return { ok: false, error: 'Use whole rupees, with the price not above the MRP.' };
  }
  const body = {};
  body[now.sku] = { product_id: String(x.product_id), price: { mrp: m, selling_price: p, currency: 'INR' } };
  const res = (fkCall_(token, FK_HOST + '/sellers/listings/v3/update/price', body) || {})[now.sku] || {};
  if (String(res.status).toLowerCase() === 'failure' || !res.status) {
    return { ok: false, error: 'Flipkart refused: ' + JSON.stringify(res.errors || res.attribute_errors || res).slice(0, 300) };
  }
  return { ok: true, sku: now.sku, title: now.title, mrp: m, price: p, changed: true };
}

/** Seller cancellation of the open items of these orders. */
function fkCancel_(token, orderIds, reason) {
  if (['cannot_procure_item', 'not_enough_inventory'].indexOf(reason) < 0) {
    return { ok: false, error: 'Choose a reason.' };
  }
  const shipments = [];
  fkOpen_(token, ['APPROVED', 'PACKED', 'READY_TO_DISPATCH']).forEach(function (sh) {
    const groups = (sh.orderItems || []).filter(function (it) {
      return orderIds.indexOf(String(it.orderId)) >= 0 && it.cancellationGroupId;
    }).map(function (it) { return String(it.cancellationGroupId); });
    if (groups.length) {
      shipments.push({ shipmentId: String(sh.shipmentId), locationId: String(sh.locationId),
        cancellationGroupIds: groups, reason: reason });
    }
  });
  if (!shipments.length) return { ok: false, error: 'Flipkart has no open shipment for this order.' };
  const r = fkResults_(fkCall_(token, FK_HOST + '/sellers/v3/shipments/cancel', { shipments: shipments }));
  if (!r.done.length) return { ok: false, error: r.failed[0] || 'Flipkart did not cancel it.' };
  return { ok: true, done: r.done, failed: r.failed };
}

/** Delivery executives who are at your place now. */
function fkOtcTasks_(token) {
  const list = [];
  const errors = fkEachLocation_(token, function (loc) {
    const res = fkCall_(token, FK_HOST + '/sellers/v3/returns/tasks/initial-load',
      { sellerLocationId: loc, taskType: 'RETURN' });
    const all = res.feDetails || {};
    Object.keys(all).forEach(function (id) {
      const x = all[id], task = x.task || {};
      list.push({ feId: id, taskId: String(task.id || ''), status: String(task.status || ''),
        name: String(x.feName || id), partner: String(x.logisticPartner || '') });
    });
  });
  if (!list.length && errors.length) return { ok: false, error: errors[0] };
  return { ok: true, list: list };
}

/** Reads every scanned parcel, as Flipkart asks, then gets the End OTC. */
function fkOtcEnd_(token, feId, taskId) {
  if (!feId || !taskId) return { ok: false, error: 'No delivery executive chosen.' };
  let res = fkCall_(token, FK_HOST + '/sellers/v3/returns/tasks/shipments',
    { taskId: taskId, feId: feId, pageSize: 25 });
  for (let i = 0; i < 40 && res.hasMore && res.nextUrl; i++) {
    res = fkCall_(token, fkUrl_(res.nextUrl));
  }
  const end = fkCall_(token, FK_HOST + '/sellers/v3/returns/otc/end/details',
    { feId: feId, taskId: taskId, taskType: 'RETURN' });
  return { ok: true, otc: String(end.otc || ''), scanned: Number(end.totalScanned) || 0 };
}

/** Courier and delivery place of one shipment, as Flipkart has them now. */
function fkDetail_(token, id) {
  const res = fkCall_(token, FK_HOST + '/sellers/v3/shipments/' + encodeURIComponent(id));
  const s = (res.shipments || [])[0];
  if (!s) return { ok: false, error: 'Flipkart has no details for this shipment.' };
  return fkDetailOf_(s);
}

/** The parts of one Flipkart shipment that the app shows. */
function fkDetailOf_(s) {
  const to = s.deliveryAddress || {}, buyer = s.buyerDetails || {};
  const courier = s.courierDetails || {};
  const out = courier.deliveryDetails || {}, pickup = courier.pickupDetails || {};
  return { ok: true,
    name: [buyer.firstName || to.firstName, buyer.lastName || to.lastName].filter(String).join(' ').trim(),
    place: [to.city, to.state, to.pinCode || to.pincode].filter(Boolean).join(', '),
    courier: String(out.vendorName || pickup.vendorName || ''),
    tracking: String(out.trackingId || ''),
    pickupTracking: String(pickup.trackingId || ''),
  };
}

/** The shipments of these orders, and which of the orders they cover. */
function fkByOrder_(token, wanted, states) {
  const ids = [], orders = [];
  fkOpen_(token, states).forEach(function (sh) {
    const order = String(((sh.orderItems || [])[0] || {}).orderId || '');
    if (wanted.indexOf(order) < 0 || ids.length >= 100) return;
    ids.push(String(sh.shipmentId));
    orders.push(order);
  });
  return { ids: ids, orders: orders };
}

/** Shipments Flipkart still waits for, as it sends them. */
function fkOpen_(token, states) {
  const out = [];
  const now = new Date();
  let res = fkCall_(token, FK_HOST + '/sellers/v3/shipments/filter/', {
    filter: { type: 'preDispatch', states: states,
      orderDate: { from: new Date(now.getTime() - FK_LABEL_DAYS * 864e5).toISOString(), to: now.toISOString() } },
    pagination: { pageSize: 20 },
  });
  for (let page = 0; page < 50; page++) {
    out.push.apply(out, res.shipments || []);
    if (!res.hasMore || !res.nextPageUrl) break;
    res = fkCall_(token, fkUrl_(res.nextPageUrl));
  }
  return out;
}

/** Size and tax of each listing sku, only from what the app holds. */
function fkProducts_(account) {
  const links = {}, masters = {}, lower = {}, gst = {};
  azQuery_('listingMap').forEach(function (l) {
    if (l.master && l.account === account) links[String(l.sku).toLowerCase()] = l.master;
  });
  azQuery_('categories').forEach(function (x) { gst[String(x.name || x._id)] = x.gst; });
  azQuery_('masterSkus').forEach(function (m) {
    const code = String(m.code || m._id);
    masters[code] = m;
    lower[code.toLowerCase()] = code;
  });
  return function (sku) {
    const k = String(sku || '').trim().toLowerCase();
    const m = masters[links[k] || lower[k]];
    if (!m) return { problem: 'SKU ' + sku + ' is not linked to a master SKU' };
    const info = m.info || {};
    const size = {};
    const missing = ['length', 'breadth', 'height', 'weight'].filter(function (f) {
      size[f] = Number(info[f]);
      return !(size[f] > 0);
    });
    if (missing.length) return { problem: 'Add ' + missing.join(', ') + ' for ' + (m.code || m._id) };
    const tax = gst[String(m.category || '')];
    if (tax === null || tax === undefined || tax === '' || isNaN(Number(tax))) {
      return { problem: 'Add the GST % of the category of ' + (m.code || m._id) };
    }
    return { size: size, tax: Number(tax) };
  };
}

/** The request to pack one shipment, or why it can't be packed from here. */
function fkPlan_(sh, product) {
  const items = sh.orderItems || [];
  const row = {
    shipmentId: String(sh.shipmentId),
    orderId: String((items[0] || {}).orderId || ''),
    sku: items.map(function (i) { return i.sku; }).join(', '),
    qty: items.reduce(function (a, i) { return a + (Number(i.quantity) || 1); }, 0),
    by: String(sh.dispatchByDate || '').slice(0, 10),
  };
  const subs = sh.subShipments || [];
  if (sh.hold) row.problem = 'On hold at Flipkart';
  else if (sh.dispatchAfterDate && new Date(sh.dispatchAfterDate) > new Date()) {
    row.problem = 'Upcoming: Flipkart has not opened it for packing yet';
  }
  else if (items.length !== 1 || row.qty !== 1 || subs.length > 1) {
    row.problem = 'More than one piece: pack it on the Flipkart panel';
  }
  if (row.problem) return { row: row };
  const p = product(items[0].sku);
  if (p.problem) {
    row.problem = p.problem;
    return { row: row };
  }
  return { row: row, body: {
    shipmentId: row.shipmentId,
    locationId: sh.locationId,
    taxItems: [{ orderItemId: String(items[0].orderItemId), taxRate: p.tax, quantity: 1 }],
    subShipments: [{ subShipmentId: subs.length ? subs[0].subShipmentId : 'SS-1', dimensions: p.size }],
    invoices: [{ orderId: row.orderId, invoiceDate: Utilities.formatDate(new Date(), 'Asia/Kolkata', 'yyyy-MM-dd') }],
  } };
}

/** What can be packed now, and what already has a label. */
function fkReady_(token, account) {
  const product = fkProducts_(account);
  const toPack = fkOpen_(token, ['APPROVED']).map(function (sh) { return fkPlan_(sh, product).row; });
  const packed = fkOpen_(token, ['PACKED', 'READY_TO_DISPATCH']).map(function (sh) {
    const items = sh.orderItems || [];
    return {
      shipmentId: String(sh.shipmentId),
      orderId: String((items[0] || {}).orderId || ''),
      sku: items.map(function (i) { return i.sku; }).join(', '),
      ready: String((items[0] || {}).status || '') === 'READY_TO_DISPATCH',
    };
  });
  return { ok: true, toPack: toPack, packed: packed };
}

/** Flipkart answers one line per shipment, also on success of the call. */
function fkResults_(res) {
  const done = [], failed = [];
  (res.shipments || []).forEach(function (s) {
    if (String(s.status || s.processingStatus).toUpperCase() === 'SUCCESS') done.push(s.shipmentId);
    else failed.push(s.shipmentId + ': ' + (s.errorMessage || s.errorCode || 'refused'));
  });
  return { done: done, failed: failed };
}

function fkPack_(token, account, ids) {
  const product = fkProducts_(account);
  // Built again here, so only what Flipkart and the app say now is sent.
  const bodies = fkOpen_(token, ['APPROVED']).filter(function (sh) {
    return ids.indexOf(String(sh.shipmentId)) >= 0;
  }).map(function (sh) { return fkPlan_(sh, product).body; }).filter(Boolean);
  if (!bodies.length) return { ok: false, error: 'None of these can be packed now. Refresh the list.' };
  const done = [], failed = [];
  for (let i = 0; i < bodies.length; i += 25) {
    const r = fkResults_(fkCall_(token, FK_HOST + '/sellers/v3/shipments/labels',
      { shipments: bodies.slice(i, i + 25) }));
    done.push.apply(done, r.done);
    failed.push.apply(failed, r.failed);
  }
  return { ok: true, done: done, failed: failed };
}

/** The labels (and invoices) of packed shipments as one PDF. */
function fkLabels_(token, ids) {
  const r = UrlFetchApp.fetch(FK_HOST + '/sellers/v3/shipments/' +
    ids.map(encodeURIComponent).join(',') + '/labels', {
    headers: { Authorization: 'Bearer ' + token, Accept: 'application/pdf' },
    muteHttpExceptions: true,
  });
  if (r.getResponseCode() !== 200) {
    return { ok: false, error: 'Flipkart ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 300) +
      ' (a new label can take a minute)' };
  }
  return { ok: true, pdf: Utilities.base64Encode(r.getContent()) };
}

function fkDispatch_(token, ids) {
  const byPlace = {}, waiting = [];
  fkOpen_(token, ['PACKED']).forEach(function (sh) {
    if (ids.indexOf(String(sh.shipmentId)) < 0) return;
    waiting.push(String(sh.shipmentId));
    (byPlace[sh.locationId] = byPlace[sh.locationId] || []).push(String(sh.shipmentId));
  });
  // Ones marked ready earlier count as done.
  const ready = fkOpen_(token, ['READY_TO_DISPATCH']).map(function (sh) { return String(sh.shipmentId); });
  const done = ids.filter(function (id) { return waiting.indexOf(id) < 0 && ready.indexOf(id) >= 0; });
  const failed = [];
  Object.keys(byPlace).forEach(function (place) {
    for (let i = 0; i < byPlace[place].length; i += 25) {
      const r = fkResults_(fkCall_(token, FK_HOST + '/sellers/v3/shipments/dispatch',
        { shipmentIds: byPlace[place].slice(i, i + 25), locationId: place }));
      done.push.apply(done, r.done);
      failed.push.apply(failed, r.failed);
    }
  });
  if (!done.length && !failed.length) return { ok: false, error: 'These are not waiting to be marked ready.' };
  return { ok: true, done: done, failed: failed };
}

// ---------- Stock: app -> Flipkart ----------

/** Runs after the orders, when this account's stock switch is on. */
function fkStockAccount_(account, token, started) {
  const cache = CacheService.getScriptCache();
  const stampKey = 'fkStamp' + account;
  try {
    const set = azStockSetting_(account);
    if (!set) return;
    const first = azSettingsAll_().filter(function (d) { return d._id === 'priority'; })[0];
    const stamp = [JSON.stringify(first || {}), set.skus || '', azNewest_('stockMoves', 'at'),
      azNewest_('orders', 'createdAt')].join('|');
    if (cache.get(stampKey) === stamp) return;
    const wanted = String(set.skus || '').split(/[\n,]+/).map(function (x) {
      return x.trim().toLowerCase();
    }).filter(String);
    const data = azStockData_(stamp.split('|').slice(-2).join('|'));
    const links = {}, mine = [];
    data.links.forEach(function (l) {
      if (!l.master || !l.sku) return;
      links[(l.account + '|' + l.sku).toLowerCase()] = l.master;
      if (l.account === account &&
          (!wanted.length || wanted.indexOf(String(l.sku).toLowerCase()) >= 0)) mine.push(l);
    });
    const sellable = azSellable_(data.masters, data.jobs, data.orders, links);
    let updated = 0, noStock = 0, skipped = 0, failed = 0, why = '', done = true;
    for (let i = 0; i < mine.length; i += 10) {
      if (Date.now() - started > 5 * 60000) { done = false; break; }
      const want = {};
      mine.slice(i, i + 10).forEach(function (l) {
        let qty = sellable(l.master);
        if (qty === null) { noStock++; return; }
        // Stock priority: little stock goes only to the chosen accounts.
        if (first && first.on && (first.accounts || []).length &&
            qty <= Number(first.below || 0) && first.accounts.indexOf(account) < 0) qty = 0;
        if (cache.get('fkq_' + account + l.sku) !== String(qty)) want[String(l.sku)] = qty;
      });
      const skus = Object.keys(want);
      if (!skus.length) continue;
      const found = fkCall_(token, FK_HOST + '/sellers/listings/v3/' +
        skus.map(encodeURIComponent).join(',')).available || {};
      const body = {};
      skus.forEach(function (sku) {
        const d = found[sku];
        const places = (d && d.locations) || [];
        // Only your own single location: FBF stock is Flipkart's to count,
        // and writing one number to several places would sell it twice.
        if (!d || d.fulfillment_profile !== 'NON_FBF' || places.length !== 1) { skipped++; return; }
        if (Number(places[0].inventory) === want[sku]) {
          cache.put('fkq_' + account + sku, String(want[sku]), 3600);
          return;
        }
        body[sku] = { product_id: d.product_id, locations: [{ id: places[0].id, inventory: want[sku] }] };
      });
      if (!Object.keys(body).length) continue;
      const res = fkCall_(token, FK_HOST + '/sellers/listings/v3/update/inventory', body);
      Object.keys(body).forEach(function (sku) {
        const x = res[sku] || {};
        if (String(x.status).toLowerCase() === 'failure' || !x.status) {
          failed++;
          why = sku + ': ' + (((x.errors || [])[0] || {}).description || 'refused');
        } else {
          updated++;
          cache.put('fkq_' + account + sku, String(want[sku]), 3600);
        }
      });
    }
    let note = 'Stock: ' + mine.length + ' SKUs, ' + updated + ' updated';
    if (noStock) note += ', ' + noStock + ' without stock';
    if (skipped) note += ', ' + skipped + ' skipped (FBF, many locations or not found)';
    if (failed) note += ', ' + failed + ' failed (' + why + ')';
    azStockNote_(account, note);
    if (done) cache.put(stampKey, stamp, failed ? 900 : 3600); // a refused SKU waits too
  } catch (e) {
    console.error(account + ' stock: ' + e.message);
    azStockNote_(account, 'Stock update failed: ' + e.message);
  }
}

// ---------- Auto Processor schedules, run here so the PC can be off ----------

/** A Firestore value as plain JS, lists included. */
function fkDeep_(v) {
  if (!v) return null;
  if ('arrayValue' in v) return (v.arrayValue.values || []).map(fkDeep_);
  if ('mapValue' in v) {
    const o = {}, f = v.mapValue.fields || {};
    Object.keys(f).forEach(function (k) { o[k] = fkDeep_(f[k]); });
    return o;
  }
  return azValue_(v);
}

/** Whether a schedule starts now: its day, and at most an hour after its time. */
function fkDue_(x, clock, weekday) {
  if (x.on === false) return false;
  if ((x.days || []).map(Number).indexOf(weekday) < 0) return false;
  const mins = function (t) { const p = String(t).split(':'); return Number(p[0]) * 60 + Number(p[1]); };
  const late = mins(clock) - mins(x.time || '09:00');
  return late >= 0 && late < 60;
}

/** Whether an accepted order must leave soon enough for the chosen SLA. */
function fkSla_(sh, sla, now) {
  if (sh.hold || (sh.dispatchAfterDate && new Date(sh.dispatchAfterDate) > now)) return false; // upcoming
  if (!sla) return true;
  if (!sh.dispatchByDate) return false;
  const by = new Date(sh.dispatchByDate);
  if (sla === 'today') {
    const day = function (d) { return Utilities.formatDate(d, 'Asia/Kolkata', 'yyyy-MM-dd'); };
    return day(by) <= day(now);
  }
  return by.getTime() - now.getTime() <= Number(sla) * 36e5;
}

/** Writes these fields on the app's orders of one shipment. */
function fkMark_(sh, fields) {
  const order = String(((sh.orderItems || [])[0] || {}).orderId || '');
  if (!order) return;
  azQuery_('orders', ['orderId', 'EQUAL', order]).forEach(function (o) {
    fkPatch_('projects/' + FK_PROJECT + '/databases/(default)/documents/orders/' + o._id, fields);
  });
}

/**
 * Accepts and packs the new orders of a due schedule, which makes their label.
 * With "manifest" they are marked ready to dispatch a little later, once
 * Flipkart has packed them.
 */
function fkSchedules_(props) {
  const doc = fkDb_(FK_DOCS + '/settings/schedules', 'get').fields || {};
  // "Process each new order at once" has its own switch.
  const instant = fkDeep_(doc.instant) || {};
  const timed = !(doc.enabled && doc.enabled.booleanValue === false);
  if (!timed && !instant.on) return;
  const list = timed ? fkDeep_(doc.list) || [] : [];
  const now = new Date();
  const day = Utilities.formatDate(now, 'Asia/Kolkata', 'yyyy-MM-dd');
  const clock = Utilities.formatDate(now, 'Asia/Kolkata', 'HH:mm');
  const weekday = Number(Utilities.formatDate(now, 'Asia/Kolkata', 'u'));
  // What is done is noted per account, so one account that fails does not make
  // the others run again.
  const markOf = function (x) { return 'SRV_' + x.time + (x.accounts || []).join(); };
  const doneFor = function (x, account) {
    return !x.instant && (props.getProperty(markOf(x)) === day ||
      props.getProperty(markOf(x) + '|' + account) === day);
  };
  const due = list.filter(function (x) {
    return fkDue_(x, clock, weekday) && props.getProperty(markOf(x)) !== day;
  });
  if (instant.on) {
    due.push({ instant: true, time: clock, sla: '', manifest: true, accounts: instant.accounts || [] });
  }
  const cache = CacheService.getScriptCache();
  // The addresses that get every schedule's email, set in the app.
  let every = '';
  if (due.some(function (x) { return !x.instant; })) {
    try {
      const mail = fkDb_(FK_DOCS + '/settings/scheduleMail', 'get').fields || {};
      every = String(azValue_(mail.emails) || '');
    } catch (e) {
      console.log('Schedule email list: ' + e.message); // never saved yet
    }
  }

  const errors = [];
  // One email for the whole run; the first run of a schedule is told even
  // when there was nothing to do.
  const news = [], told = [];
  let acted = false;
  const first = due.filter(function (x) {
    return !x.instant && props.getProperty('SRVMAIL_' + markOf(x)) !== day;
  });
  // What each due schedule did, for the history table of the app.
  const runs = due.map(function (x) {
    return { id: 'AUTO-' + day + '-' + String(x.time || '09:00').replace(':', ''),
      instant: x.instant === true,
      at: now.getTime(), held: 0, channels: [], orders: [], lines: [], fails: [] };
  });
  const runOf = function (x) { return runs[due.indexOf(x)]; };
  const run = function (c) {
    if (!chanOn_(c.account, 'active')) return;
    const mine = due.filter(function (x) {
      return (!(x.accounts || []).length || x.accounts.indexOf(c.account) >= 0) &&
        !doneFor(x, c.account);
    });
    const key = 'SRVWAIT_' + c.n;
    let waiting = JSON.parse(props.getProperty(key) || '[]');
    if (!mine.length && !waiting.length) return;
    const token = fkToken_(c.n, c.id, c.secret);
    const notes = [];

    mine.forEach(function (x) {
      const kept = runOf(x);
      kept.channels.push(c.account);
      const open = fkOpen_(token, ['APPROVED']);
      const ids = open
        .filter(function (sh) {
          // A shipment Flipkart just refused is left alone for half an hour.
          return fkSla_(sh, String(x.sla || ''), now) &&
            !(x.instant && cache.get('ins_' + sh.shipmentId));
        })
        .map(function (sh) { return String(sh.shipmentId); }).slice(0, 100);
      for (let i = 0; i < ids.length; i += 25) {
        const chunk = ids.slice(i, i + 25);
        const res = fkPack_(token, c.account, chunk);
        if (x.instant) {
          const made = (res.done || []).map(String);
          chunk.forEach(function (id) {
            if (made.indexOf(id) < 0) cache.put('ins_' + id, '1', 1800);
          });
        }
        if (res.ok === false) {
          notes.push(res.error);
          kept.fails.push({ o: '', a: c.account, why: String(res.error) });
          continue;
        }
        fkKeep_(kept, c.account, open, res);
        if (x.manifest === true) {
          (res.done || []).forEach(function (id) { waiting.push(String(id)); });
        } else {
          open.forEach(function (sh) {
            if ((res.done || []).map(String).indexOf(String(sh.shipmentId)) < 0) return;
            fkMark_(sh, { status: 'Ready to ship', auto: true });
          });
          if ((res.done || []).length) notes.push(res.done.length + ' labels ready to download');
        }
        (res.failed || []).forEach(function (f) { notes.push(f); });
      }
    });
    const packedNow = mine.some(function (x) { return runOf(x).orders.length > 0; });
    // Saved first, so a stop half way still gets them marked ready next time.
    props.setProperty(key, JSON.stringify(waiting.slice(-200)));

    if (waiting.length) {
      if (packedNow) Utilities.sleep(20000);
      const found = fkOpen_(token, ['PACKED']).filter(function (sh) {
        return waiting.indexOf(String(sh.shipmentId)) >= 0;
      });
      if (found.length) {
        const res = fkDispatch_(token, found.map(function (sh) { return String(sh.shipmentId); }));
        const done = (res.done || []).map(String);
        found.forEach(function (sh) {
          if (done.indexOf(String(sh.shipmentId)) < 0) return;
          fkMark_(sh, { status: 'Ready to ship', manifest: day, auto: true });
        });
        (res.failed || []).forEach(function (f) { notes.push(f); });
        waiting = waiting.filter(function (id) { return done.indexOf(id) < 0; });
        props.setProperty(key, JSON.stringify(waiting));
        notes.unshift(done.length + ' shipments ready to dispatch');
      }
    }

    if (notes.length) {
      console.log(c.account + ': ' + notes.join(' | '));
      acted = true;
    }
    mine.forEach(function (x) {
      told.push(x);
      if (!x.instant) props.setProperty(markOf(x) + '|' + c.account, day);
    });
    notes.forEach(function (line) { news.push(c.account + ': ' + line); });
    if (!notes.length && mine.some(function (x) { return first.indexOf(x) >= 0; })) {
      news.push(c.account + ': ran, no new orders');
    }
  };
  // One account's trouble must not hold back the others.
  fkConnections_(props).forEach(function (c) {
    try {
      run(c);
    } catch (e) {
      errors.push(c.account + ': ' + e.message);
      const mine = first.filter(function (x) {
        return !(x.accounts || []).length || x.accounts.indexOf(c.account) >= 0;
      });
      if (mine.length) {
        news.push(c.account + ': could not run. ' + String(e.message).slice(0, 120));
        mine.forEach(function (x) { told.push(x); });
      }
    }
  });
  fkScheduleMail_(props, news, told, first.length > 0 || acted, every, day, markOf);
  try {
    fkRuns_(runs);
  } catch (e) {
    console.error('History: ' + e.message);
  }
  if (errors.length) throw new Error(errors.join(' | ')); // tried again next run

  due.forEach(function (x) { if (!x.instant) props.setProperty(markOf(x), day); });
}

/** Sends the one email of a run. With no address saved, the admins get it. */
function fkScheduleMail_(props, news, told, wanted, every, day, markOf) {
  if (!wanted || !news.length) return;
  try {
    let emails = told.map(function (x) { return String(x.emails || ''); })
      .concat(told.some(function (x) { return !x.instant; }) ? [every] : [])
      .join(',').split(',').map(function (e) { return e.trim(); })
      .filter(function (e, i, all) { return e && all.indexOf(e) === i; });
    if (!emails.length && told.some(function (x) { return !x.instant; })) {
      emails = azQuery_('members', ['role', 'EQUAL', 'Admin'])
        .map(function (m) { return String(m.email || ''); })
        .filter(String);
    }
    if (!emails.length) return;
    const times = told.filter(function (x) { return !x.instant; })
      .map(function (x) { return x.time; })
      .filter(function (v, i, all) { return all.indexOf(v) === i; });
    MailApp.sendEmail(emails.join(','), 'SellOrganise auto process' +
      (times.length ? ' ' + times.join(', ') : ''), news.join('\n'));
    told.forEach(function (x) {
      if (!x.instant) props.setProperty('SRVMAIL_' + markOf(x), day);
    });
  } catch (e) {
    console.error('Schedule email: ' + e.message);
  }
}

/** Puts the packed and refused shipments of one account into a run. */
function fkKeep_(kept, account, open, res) {
  const done = (res.done || []).map(String);
  open.forEach(function (sh) {
    if (done.indexOf(String(sh.shipmentId)) < 0) return;
    (sh.orderItems || []).forEach(function (it) {
      const order = String(it.orderId || '');
      if (kept.orders.indexOf(order) < 0) kept.orders.push(order);
      if (kept.lines.length < 250) {
        kept.lines.push({ o: order, a: account, s: String(it.sku || ''), q: Number(it.quantity) || 1 });
      }
    });
  });
  (res.failed || []).forEach(function (why) {
    if (kept.fails.length < 60) kept.fails.push({ o: '', a: account, why: String(why) });
  });
}

/** Adds runs to settings/autoRuns, newest first; the last 30 are kept. */
function fkRuns_(runs) {
  // Order-by-order runs are kept only when something happened.
  const made = runs.filter(function (r) {
    return r.channels.length && (!r.instant || r.orders.length || r.fails.length);
  });
  if (!made.length) return;
  made.forEach(function (r) { r.held = r.fails.length; });
  const name = 'projects/' + FK_PROJECT + '/databases/(default)/documents/settings/autoRuns';
  let old = [];
  try {
    old = fkDeep_((fkDb_(FK_DOCS + '/settings/autoRuns', 'get').fields || {}).list) || [];
  } catch (e) {
    if (String(e.message).indexOf('404') < 0 && String(e.message).indexOf('NOT_FOUND') < 0) throw e;
  }
  // A schedule tried again keeps the time and the orders of its first run.
  made.forEach(function (r) {
    const was = old.filter(function (o) { return o.id === r.id; })[0];
    if (!was) return;
    r.at = was.at || r.at;
    ['channels', 'orders'].forEach(function (k) {
      r[k] = (was[k] || []).concat(r[k]).filter(function (v, i, all) { return all.indexOf(v) === i; });
    });
    r.lines = (was.lines || []).concat(r.lines).slice(0, 250);
  });
  const ids = made.map(function (r) { return r.id; });
  const list = made.concat(old.filter(function (r) { return ids.indexOf(r.id) < 0; })).slice(0, 30);
  const value = function (v) {
    if (Array.isArray(v)) return { arrayValue: { values: v.map(value) } };
    if (v && typeof v === 'object') {
      const f = {};
      Object.keys(v).forEach(function (k) { f[k] = value(v[k]); });
      return { mapValue: { fields: f } };
    }
    return fkValue_(v);
  };
  fkDb_(FK_DOCS + ':commit', 'post', { writes: [{
    update: { name: name, fields: { list: value(list) } },
    updateMask: { fieldPaths: ['list'] },
  }] });
}

/* ---------- Product pictures from the listings ---------- */

/**
 * Gives every master SKU without a picture the one of a linked listing. Only
 * the address of the picture is kept. Runs every six hours, and
 * at once after a listing sync: it reads every SKU, and reads are limited.
 */
function photoSync_(props, started) {
  const cache = CacheService.getScriptCache();
  if (cache.get('photoSync') || Date.now() - started > 3 * 60000) return;
  cache.put('photoSync', '1', 21600);
  const pictures = {}; // account|sku -> address
  // Flipkart's API gives no pictures, only the address of the listing's page.
  const rows = azQuery_('listingMap');
  let more = false;
  fkConnections_(props).forEach(function (c) {
    if (!chanOn_(c.account, 'active')) return;
    try {
      const skus = rows.filter(function (l) {
        return l.account === c.account && l.sku && !l.image;
      }).map(function (l) { return String(l.sku); });
      if (fkPictures_(fkToken_(c.n, c.id, c.secret), c.account, skus, pictures, started)) more = true;
    } catch (e) {
      console.error(c.account + ' pictures: ' + e.message);
    }
  });
  if (more) cache.put('photoSync', '1', 600); // the rest soon
  apiAll_(props).forEach(function (c) {
    if (c.portal !== 'Amazon' || !chanOn_(c.account, 'active')) return;
    try {
      azPictures_(c, pictures, started);
    } catch (e) {
      console.error(c.account + ' pictures: ' + e.message);
    }
  });
  if (!Object.keys(pictures).length) return;
  const masters = {}, lower = {};
  azQuery_('masterSkus').forEach(function (m) {
    masters[m._id] = m;
    lower[m._id.toLowerCase()] = m._id;
  });
  const links = {};
  rows.forEach(function (l) {
    if (!l.sku) {
      // A blank row an earlier version of this code made: only a picture.
      if (l.image && !l.account && !l.master) fkDb_('https://firestore.googleapis.com/v1/' +
        l._name.split('/').map(encodeURIComponent).join('/'), 'delete');
      return;
    }
    const key = (l.account + '|' + l.sku).toLowerCase();
    if (l.master) links[key] = l.master;
    // The listing's own picture stays on its channel SKU.
    if (pictures[key] && l.image !== pictures[key] && Date.now() - started < 5 * 60000) {
      fkPatch_(l._name, { image: pictures[key] });
    }
  });
  let added = 0;
  Object.keys(pictures).forEach(function (key) {
    const sku = key.slice(key.indexOf('|') + 1);
    const m = masters[links[key] || lower[sku]];
    if (!m || m.photo || Date.now() - started > 5 * 60000) return;
    fkPatch_(m._name, { photo: pictures[key] });
    m.photo = pictures[key];
    added++;
  });
  console.log('pictures: ' + Object.keys(pictures).length + ' listings, ' + added + ' added');
}

/**
 * The picture on each listing's own page, a few pages a run. A page that
 * refuses us ends it until the next round. True when some are still to do.
 */
function fkPictures_(token, account, skus, out, started) {
  const cache = CacheService.getScriptCache();
  const todo = skus.filter(function (sku) { return !cache.get('nopic_' + account + sku); });
  const pages = {}; // product -> picture
  let fetched = 0;
  for (let i = 0; i < todo.length; i += 10) {
    const part = todo.slice(i, i + 10);
    const got = fkCall_(token, FK_HOST + '/sellers/listings/v3/' +
      part.map(encodeURIComponent).join(',')).available || {};
    for (let k = 0; k < part.length; k++) {
      const x = got[part[k]] || {};
      const address = String(x.product_url || '');
      if (address.indexOf('https://www.flipkart.com/') !== 0) {
        cache.put('nopic_' + account + part[k], '1', 21600);
        continue;
      }
      const product = String(x.product_id || address);
      if (pages[product] === undefined) {
        if (fetched >= 40 || Date.now() - started > 4 * 60000) return true;
        fetched++;
        const r = UrlFetchApp.fetch(address, { muteHttpExceptions: true });
        if (r.getResponseCode() !== 200) {
          if (r.getResponseCode() === 404) { pages[product] = ''; }
          else throw new Error('Flipkart page answered ' + r.getResponseCode());
        } else {
          const found = r.getContentText().match(/property="og:image"[^>]*content="(https:[^"]+)"/i);
          pages[product] = found ? found[1].replace('/image/300/300/', '/image/160/160/') : '';
        }
      }
      if (pages[product]) out[(account + '|' + part[k]).toLowerCase()] = pages[product];
      else cache.put('nopic_' + account + part[k], '1', 21600);
    }
  }
  return false;
}

function azPictures_(c, out, started) {
  const token = azToken_(c);
  let page = '';
  for (let i = 0; i < 50 && Date.now() - started < 4 * 60000; i++) {
    const r = UrlFetchApp.fetch(AZ_HOST + '/listings/2021-08-01/items/' +
      encodeURIComponent(c.fields.sellerId) + '?marketplaceIds=' + AZ_MARKET +
      '&includedData=summaries&pageSize=20' + (page ? '&pageToken=' + encodeURIComponent(page) : ''),
      { headers: { 'x-amz-access-token': token }, muteHttpExceptions: true });
    if (r.getResponseCode() !== 200) {
      throw new Error('Amazon ' + r.getResponseCode() + ': ' + r.getContentText().slice(0, 200));
    }
    const res = JSON.parse(r.getContentText() || '{}');
    (res.items || []).forEach(function (it) {
      const image = ((it.summaries || [])[0] || {}).mainImage || {};
      const url = String(image.link || '').replace(/\.(jpg|jpeg|png)$/i, '._SS160_.$1');
      if (it.sku && url.indexOf('https:') === 0) out[(c.account + '|' + it.sku).toLowerCase()] = url;
    });
    page = (res.pagination || {}).nextToken || '';
    if (!page) break;
    Utilities.sleep(250);
  }
}
