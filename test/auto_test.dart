import 'package:sellorganise/screens/mobile/actions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/auto.dart';
import 'package:sellorganise/data.dart' as data;
import 'package:sellorganise/ims/order_logic.dart';
import 'package:sellorganise/ims/xlsx.dart';
import 'package:sellorganise/import_orders.dart';
import 'package:sellorganise/trash.dart';
import 'package:sellorganise/screens/process_screen.dart' show pickList;
import 'package:sellorganise/screens/ops_board.dart' show stageOf, dayTotals;
import 'package:sellorganise/screens/batch_page.dart' show groupBatches, batchOpen;
import 'package:sellorganise/screens/returns_page.dart' show returnTab;
import 'package:sellorganise/screens/dashboard_screen.dart' show topSkus;
import 'package:sellorganise/label_store.dart' show labelKey, labelDaysLeft;
import 'package:sellorganise/processor.dart';
import 'package:sellorganise/screens/putaway_page.dart'
    show addToPutaway, completePutaway, putawayTab;
import 'package:sellorganise/screens/dispatch_page.dart' show toVerify;
import 'package:sellorganise/ims/shelf_labels.dart' show shelfLabelsHtml;
import 'package:sellorganise/screens/api_screen.dart' show channelState;
import 'package:sellorganise/ims/logic.dart' show Msku;

void main() {
  setUp(() => data.db = FakeFirebaseFirestore());

  Future<num> good() async =>
      (await data.col('masterSkus').doc('A').get()).data()!['inv']['Main']['good'] as num;

  test('order file: columns, status words and dates', () {
    final (rows, errors) = readOrderSheet([
      ['Sub Order No', 'SKU', 'Quantity', 'Order Date', 'Reason for Credit Entry'],
      ['111_1', 'X', '2', '24-12-2026', 'RTO_COMPLETE'],
      ['112_1', 'X', '', '2026-12-24 10:00', 'READY_TO_SHIP'],
    ]);
    expect(errors, isEmpty);
    expect(rows.map((r) => r.status), ['RTO', 'Ready to ship']);
    expect(rows.map((r) => r.date), ['2026-12-24', '2026-12-24']);
    expect(rows.last.qty, 1);
  });

  test('stock follows an order once: out, back, damaged', () async {
    await data.col('masterSkus').doc('A').set({
      'code': 'A',
      'inv': {'Main': {'good': 10, 'bad': 0}},
    });
    await data.col('listingMap').doc('l').set({'sku': 'X', 'account': 'Meesho', 'master': 'A'});
    await data.col('settings').doc('auto').set({'since': Timestamp.fromDate(DateTime(2000))});
    const row = OrderRow('1', 'X', 3, status: 'Ready to ship');
    expect(await saveOrders([row], 'Meesho'), (1, 0));
    await runAutoStock();
    await runAutoStock();
    expect(await good(), 7);

    expect(await saveOrders([const OrderRow('1', 'X', 3, status: 'RTO')], 'Meesho'), (0, 1));
    await runAutoStock();
    await runAutoStock();
    expect(await good(), 7); // a return waits for its putaway

    await data.col('putaways').doc('PUT-1').set(
        {'type': 'returns', 'status': 'pending', 'items': <Object>[]});
    final (added, why) = await addToPutaway('PUT-1', 'returns', ['1']);
    expect(added, 1);
    expect(why, isEmpty);
    expect(await completePutaway('PUT-1'), isEmpty);
    await runAutoStock();
    expect(await good(), 10);
    expect(await completePutaway('PUT-1'), isNotEmpty);
    expect(await good(), 10);

    final order = (await data.col('orders').get()).docs.single.reference;
    await order.update({'damaged': true});
    await runAutoStock();
    await runAutoStock();
    expect(await good(), 7);
    final a = (await data.col('masterSkus').doc('A').get()).data()!;
    expect(a['inv']['Main']['bad'], 3);
  });

  test('deleted things can be restored', () async {
    final ref = data.col('tasks').doc('t');
    await ref.set({'title': 'Pack'});
    await trashDocs([ref]);
    expect((await ref.get()).exists, false);
    await restore((await data.col('trash').get()).docs.single);
    expect((await ref.get()).data()!['title'], 'Pack');
    expect((await data.col('trash').get()).docs, isEmpty);
  });

  test('pick list adds up pieces by SKU', () {
    expect(pickList([
      {'sku': 'A', 'qty': 1},
      {'sku': 'B', 'qty': 5},
      {'sku': 'A', 'qty': 2},
    ]), [('B', 5, 1), ('A', 3, 2)]);
  });

  test('order stages and day totals', () {
    expect(stageOf({'status': 'Pending'}), 'New');
    expect(stageOf({'status': 'Pending', 'picked': true}), 'Picked');
    expect(stageOf({'status': 'Ready to ship', 'manifest': '2026-12-25'}), 'Manifest');
    expect(stageOf({'status': 'Delivered'}), null);
    expect(dayTotals([
      {'date': 'd', 'amount': 100, 'status': 'Pending'},
      {'date': 'd', 'amount': 50, 'status': 'Cancelled'},
    ], 'd'), (1, 100));
  });

  test('picklists, returns and top SKUs', () {
    final g = groupBatches<Map<String, dynamic>>([
      {'picklist': 'PL-1', 'status': 'Pending'},
      {'status': 'Pending'},
    ], (o) => o, false);
    expect(g.keys, ['PL-1']);
    expect(batchOpen(g['PL-1']!, false), true);
    expect(returnTab({'status': 'RTO'}), 'Open');
    expect(returnTab({'status': 'RTO', 'received': 'd'}), 'Received');
    expect(returnTab({'status': 'Delivered'}), null);
    expect(topSkus([
      {'sku': 'A', 'date': '2026-12-25', 'amount': 10},
      {'sku': 'A', 'date': '2026-01-01', 'amount': 10},
    ], 7, DateTime(2026, 12, 25)), [('A', 1, 10)]);
  });

  test('a schedule in the app leaves Flipkart to the server', () {
    final orders = {
      'a': {'status': 'Pending', 'account': 'Flipkart (A)', 'sku': 'X'},
      'b': {'status': 'Pending', 'account': 'Meesho (B)', 'sku': 'X'},
    };
    final r = planAuto(
        orders, {}, {}, const AutoRules(on: true).withoutFlipkart(), 'P');
    expect({...r.changes.keys, ...r.held.keys}, {'b'});
  });

  test('auto processor keeps stock and account rules', () {
    final masters = {
      'A': Msku.fromMap('A', {'inv': {'Main': {'good': 1, 'bad': 0}}, 'counted': true})
    };
    final orders = <String, Map<String, dynamic>>{
      '1': {'sku': 'A', 'status': 'Pending', 'date': '1', 'qty': 1},
      '2': {'sku': 'A', 'status': 'Pending', 'date': '2', 'qty': 1},
      '3': {'sku': 'Z', 'status': 'Pending', 'date': '3'},
    };
    final r = planAuto(orders, masters, {}, const AutoRules(on: true), 'P');
    expect(r.changes.keys, ['1']);
    expect(r.changes['1'], {'picklist': 'P', 'auto': true});
    expect(r.held, {'2': 'Not enough stock', '3': 'SKU not linked'});
    final packed = planAuto(
        orders, masters, {}, const AutoRules(on: true, pack: true), 'P');
    expect(packed.changes['1']!['status'], 'Ready to ship');
    final two = <String, Map<String, dynamic>>{
      for (final k in ['1', '2'])
        k: {'sku': 'B', 'status': 'Pending', 'date': k, 'qty': 1},
    };
    final many = {
      'B': Msku.fromMap('B', {'inv': {'Main': {'good': 9, 'bad': 0}}, 'counted': true})
    };
    expect(
        planAuto(two, many, {}, const AutoRules(on: true, limit: 1), 'P')
            .changes
            .keys,
        ['1']);
  });

  test('channel status says when sync is not working', () {
    final now = DateTime(2026, 12, 25, 2);
    final at = Timestamp.fromDate(now.subtract(const Duration(minutes: 2)));
    String state(String? p, Map<String, dynamic>? x) =>
        channelState(p, x, now).$1;
    expect(state('Flipkart', {'ok': true, 'at': at, 'okAt': at}), 'Working');
    expect(state('Flipkart', {'ok': false, 'at': at, 'error': 'x'}), 'Not working');
    expect(
        state('Flipkart', {
          'ok': true,
          'at': Timestamp.fromDate(now.subtract(const Duration(hours: 1)))
        }),
        'Stopped');
    expect(state('Amazon', null), state('Flipkart', null));
    expect(state(null, null), 'No API added');
  });

  test('dispatch list and shelf barcodes', () {
    expect(toVerify([
      {'orderId': 'B', 'status': 'Ready to ship'},
      {'orderId': 'B', 'status': 'Ready to ship'},
      {'orderId': 'C', 'status': 'Shipped'},
    ]), ['B']);
    final html = shelfLabelsHtml(['A<1', 'Main']);
    expect(html, contains('<svg'));
    expect(html, contains('A&lt;1'));
  });

  test('putaway tabs', () {
    expect(putawayTab({'status': 'RTO', 'received': '2026-12-25'}), 'Pending');
    expect(putawayTab({'status': 'RTO', 'received': 'x', 'putaway': 'y'}),
        'Completed');
    expect(putawayTab({'status': 'RTO'}), null);
  });

  test('saved label search key and days left', () {
    expect(labelKey(' fmpc 689 '), 'FMPC689');
    final now = DateTime(2026, 12, 25);
    expect(
        labelDaysLeft(
            DateTime(2026, 12, 15).millisecondsSinceEpoch, now),
        50);
    expect(
        labelDaysLeft(
            DateTime(2026, 12, 15).millisecondsSinceEpoch, now, 'Amazon'),
        20);
  });

  test('phone scan moves an order one step only', () {
    expect(scanChange(ScanMode.pack, {'status': 'Pending'}),
        {'status': 'Ready to ship'});
    expect(scanChange(ScanMode.pack, {'status': 'Shipped'}), isNull);
    expect(scanChange(ScanMode.pack, {'status': 'Pending', 'hold': 'Yes'}),
        isNull);
    expect(scanChange(ScanMode.handover, {'status': 'Ready to ship'})?['status'],
        'Shipped');
    expect(scanChange(ScanMode.receive, {'status': 'RTO'})?['received'],
        isNotNull);
    expect(
        scanChange(
            ScanMode.receive, {'status': 'RTO', 'received': '2026-12-01'}),
        isNull);
  });

  test('phone scan never marks a marketplace order by itself', () {
    const api = {'status': 'Ready to ship', 'shipmentId': 's1'};
    expect(scanChange(ScanMode.handover, api), isNull);
    expect(scanChange(ScanMode.pack, {...api, 'status': 'Pending'}), isNull);
    expect(scanAsksPanel(api), isTrue);
    expect(scanAsksPanel({...api, 'manifest': '2026-12-29'}), isFalse);
    expect(scanAsksPanel({...api, 'status': 'Pending', 'hold': 'Yes'}), isFalse);
    expect(scanAsksPanel({'status': 'Pending'}), isFalse);
  });

  test('a repeated order ID counts once', () {
    final lines = [
      {'orderId': 'A1', 'sku': 'x', 'amount': 100, 'date': '2026-12-25'},
      {'orderId': 'a1', 'sku': 'x', 'amount': 100, 'date': '2026-12-25'},
      {'orderId': 'A1', 'sku': 'y', 'amount': 50, 'date': '2026-12-25'},
    ];
    expect(data.orderCount(lines), 1);
    expect(data.oncePerLine(lines).length, 2);
    expect(dayTotals(lines, '2026-12-25'), (1, 150));
  });

  test('clearing inventory and listings leaves orders', () async {
    data.db = FakeFirebaseFirestore();
    await data.col('masterSkus').doc('M1').set({'name': 'a'});
    await data.col('listingMap').doc('l').set({'sku': 'x', 'master': 'M1'});
    await data.col('orders').doc('o').set({'orderId': '1'});
    expect(await clearCatalog(), 2);
    expect((await data.col('masterSkus').get()).docs, isEmpty);
    expect((await data.col('orders').get()).docs.length, 1);
    expect((await data.col('trash').get()).docs.length, 2);
  });

  test('renaming an account takes its orders with it', () async {
    data.db = FakeFirebaseFirestore();
    await data.col('accounts').add({'name': 'Amazon (old account)'});
    await data.col('orders').add({'account': 'Amazon (old account)'});
    await data.renameAccount('Amazon (old account)', 'Amazon (X)');
    expect((await data.col('orders').get()).docs.first['account'], 'Amazon (X)');
    expect((await data.col('accounts').get()).docs.first['name'], 'Amazon (X)');
  });

  test('old account names are replaced and duplicates merged', () async {
    data.db = FakeFirebaseFirestore();
    for (final a in ['Flipkart (Storeplexs)', 'storeplexs fk']) {
      await data.col('accounts').add({'name': a});
    }
    await data.col('orders').add({'account': 'storeplexs fk'});
    await data.fixAccountNames();
    expect((await data.col('accounts').get()).docs.length, 1);
    expect((await data.col('orders').get()).docs.first['account'],
        'Flipkart (Storeplexs)');
  });
  test('marketplace status words', () {
    expect(mapStatus('Unshipped'), 'Pending');
    expect(mapStatus('Not yet shipped'), 'Pending');
    expect(mapStatus('Out for delivery'), 'Shipped');
    expect(mapStatus('Delivery failed'), null);
    expect(mapStatus('UNDELIVERED'), null);
    expect(mapStatus('DELIVERED'), 'Delivered');
    expect(mapStatus('SHIPPED'), 'Shipped');
    expect(mapStatus('READY_TO_SHIP'), 'Ready to ship');
  });

  test('cancel undone takes the stock out again', () {
    expect(stockStep('Shipped', 'in'), 'out');
    expect(stockStep('Shipped', 'in', damaged: true), 'damage');
    expect(stockStep('RTO', 'in'), null);
  });

  test('Flipkart order report: help sheet, wrapped SKU, order and item ID', () {
    final (rows, _) = readOrderFile([
      [
        ['How to read this report']
      ],
      [
        ['order_item_id', 'order_id', 'sku', 'quantity', 'order_item_status'],
        ['OI:1', 'OD9', '"""SKU:grill-1"""', '1', 'READY_TO_SHIP'],
        ['OI:2', 'OD9', '"""SKU:grill-1"""', '2', 'READY_TO_SHIP'],
      ],
    ]);
    expect(rows.map((r) => r.orderId), ['OD9', 'OD9']);
    expect(rows.map((r) => r.itemId), ['OI:1', 'OI:2']);
    expect(rows.first.sku, 'grill-1');
  });

  test('order files: items add up, no step back, return of a whole order',
      () async {
    data.db = FakeFirebaseFirestore();
    Future<List<Map<String, dynamic>>> all() async =>
        [for (final d in (await data.col('orders').get()).docs) d.data()];
    expect(
        await saveOrders(const [
          OrderRow('OD9', 'A', 1, itemId: 'OI:1', status: 'Delivered'),
          OrderRow('OD9', 'A', 2, itemId: 'OI:2', status: 'Delivered'),
          OrderRow('OD9', 'B', 1, itemId: 'OI:3', status: 'Delivered'),
        ], 'F'),
        (2, 0));
    expect((await all()).firstWhere((o) => o['sku'] == 'A')['qty'], 3);
    expect(
        await saveOrders(
            const [OrderRow('OD9', 'A', 1, status: 'Shipped')], 'F'),
        (0, 0));
    expect(
        await saveOrders(const [OrderRow('OD9', '', 1, status: 'RTO')], 'F'),
        (0, 2));
    expect((await all()).map((o) => o['status']).toSet(), {'RTO'});
  });

  test('stock promised to a bundle is not promised again as singles', () {
    final masters = {
      'ONE': Msku(code: 'ONE', inv: {
        'Main': {'good': 2, 'bad': 0}
      }),
      'TWO': Msku(code: 'TWO', parts: {'ONE': 2}),
    };
    final r = planAuto({
      'a': {'sku': 'TWO', 'qty': 1, 'status': 'Pending', 'date': '1'},
      'b': {'sku': 'ONE', 'qty': 1, 'status': 'Pending', 'date': '2'},
    }, masters, {}, const AutoRules(on: true), 'P');
    expect(r.changes.keys, ['a']);
    expect(r.held, {'b': 'Not enough stock'});
  });

  test('deleted sample tasks stay deleted', () async {
    data.db = FakeFirebaseFirestore();
    await data.seedIfEmpty();
    for (final d in (await data.col('tasks').get()).docs) {
      await d.reference.delete();
    }
    await data.seedIfEmpty();
    expect((await data.col('tasks').get()).docs, isEmpty);
  });

  test('an inch mark does not swallow the next rows', () {
    expect(readCsv('sku\ttitle\nA\t12" rack\nB\tpan'), [
      ['sku', 'title'],
      ['A', '12" rack'],
      ['B', 'pan'],
    ]);
  });

  test('orders saved earlier under the item ID get the real order ID', () async {
    data.db = FakeFirebaseFirestore();
    await saveOrders(const [OrderRow('OI:7', 'A', 1)], 'F');
    expect(
        await saveOrders(
            const [OrderRow('OD7', 'A', 1, itemId: 'OI:7', status: 'Shipped')],
            'F'),
        (0, 1));
    final got = (await data.col('orders').get()).docs.single.data();
    expect((got['orderId'], got['status']), ('OD7', 'Shipped'));
  });

}
