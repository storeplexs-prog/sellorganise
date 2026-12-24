import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/logic.dart';
import 'package:sellorganise/ims/xlsx.dart';

Msku one(String code, num good, {String shelf = '', num bad = 0, num? cost}) =>
    Msku(code: code, shelf: shelf, cost: cost, inv: {
      shelf.isEmpty ? mainShelf : shelf: {'good': good, 'bad': bad}
    });

Map<String, Msku> stock() => {
      'MS-LOCK1': one('MS-LOCK1', 10, cost: 5),
      'MS-LIGHT-MC': one('MS-LIGHT-MC', 7, cost: 3),
      'MS-C2-M': Msku.fromMap('MS-C2-M', {'code': 'MS-C2-M', 'locks': 2}),
    };

void main() {
  test('combo stock comes from its parts', () {
    final all = stock();
    final c = all['MS-C2-M']!;
    expect(c.parts, {'MS-LOCK1': 2, 'MS-LIGHT-MC': 1});
    expect(sellable(c, all, const {}), 5);
    expect(costOf(c, all), 13);
    final blocked = blockedFor([('MS-C2-M', 3)], all);
    expect(blocked, {'MS-LOCK1': 6, 'MS-LIGHT-MC': 3});
    expect(sellable(c, all, blocked), 2);
    expect(sellable(Msku(code: 'x'), all, const {}), null);
  });

  test('add, remove, replace', () {
    final p = planEntries(const [
      Entry(AdjType.add, 'MS-LOCK1', 5),
      Entry(AdjType.remove, 'MS-LOCK1', 3),
      Entry(AdjType.replace, 'MS-LIGHT-MC', 2),
    ], stock());
    expect(p.errors, isEmpty);
    expect(p.changes.map((c) => c.after), [15, 12, 2]);
    expect(p.changes.last.exact, true);
    expect(p.changes.last.delta, -5);
  });

  test('never below zero, bad quantities refused', () {
    final p = planEntries(const [
      Entry(AdjType.remove, 'MS-LOCK1', 11),
      Entry(AdjType.add, 'MS-LOCK1', 1.5),
      Entry(AdjType.add, 'MS-LOCK1', 0),
      Entry(AdjType.add, 'NOPE', 1, row: 9),
    ], stock());
    expect(p.changes, isEmpty);
    expect(p.errors.length, 4);
    expect(p.errors.last, startsWith('Row 9:'));
  });

  test('bundle remove takes all parts or nothing', () {
    final ok = planEntries(
        const [Entry(AdjType.remove, 'MS-C2-M', 5)], stock());
    expect({for (final c in ok.changes) c.code: c.after},
        {'MS-LOCK1': 0, 'MS-LIGHT-MC': 2});
    final no = planEntries(
        const [Entry(AdjType.remove, 'MS-C2-M', 6)], stock());
    expect(no.changes, isEmpty);
    expect(no.errors.single, contains('MS-LOCK1'));
    expect(
        planEntries(const [Entry(AdjType.replace, 'MS-C2-M', 6)], stock())
            .errors
            .length,
        1);
  });

  test('stock and shelf transfer keep the total', () {
    final p = planEntries(const [
      Entry(AdjType.stockTransfer, 'MS-LOCK1', 4),
      Entry(AdjType.shelfTransfer, 'MS-LOCK1', 6, toShelf: 'B2'),
      Entry(AdjType.shelfTransfer, 'MS-LOCK1', 1, toShelf: 'B2'),
    ], stock());
    expect(p.changes.map((c) => (c.shelf, c.good, c.after)), [
      ('Main', true, 6),
      ('Main', false, 4),
      ('Main', true, 0),
      ('B2', true, 6),
    ]);
    expect(p.changes.last.total, 6);
    expect(p.errors.length, 1);
  });

  test('remove without a shelf uses the home shelf, then others', () {
    final all = {
      'A': Msku(code: 'A', shelf: 'S2', inv: {
        'S1': {'good': 5, 'bad': 0},
        'S2': {'good': 3, 'bad': 0},
      })
    };
    final p = planEntries(const [Entry(AdjType.remove, 'A', 6)], all);
    expect(p.changes.map((c) => (c.shelf, c.after)), [('S2', 0), ('S1', 2)]);
  });

  test('kit production', () {
    final all = stock();
    final p = planKit(all['MS-C2-M']!, 4, all, 'KIT-1');
    expect({for (final c in p.changes) c.code: c.after},
        {'MS-LOCK1': 2, 'MS-LIGHT-MC': 3, 'MS-C2-M': 4});
    expect(planKit(all['MS-C2-M']!, 6, all, 'KIT-1').changes, isEmpty);
  });

  test('real Excel file: title row, blanks, any column order', () {
    final rows =
        readSheet(File('test/fixtures/stock.xlsx').readAsBytesSync());
    final (e, errors) =
        readStockSheet(rows, stock(), AdjType.remove, shelves: ['a1']);
    expect(errors, isEmpty);
    expect(e.map((x) => (x.code, x.qty, x.shelf, x.type, x.row)), [
      ('MS-LOCK1', 420, 'a1', AdjType.replace, 3),
      ('MS-LIGHT-MC', 12, '', AdjType.add, 5),
    ]);
  });

  test('our own Excel can be read back', () {
    final bytes = writeXlsx([
      ['Master SKU', 'Quantity', 'Comments'],
      ['A & B <1>', 12.5, 'ₓ "हिंदी"'],
      ['', null, 'only'],
    ]);
    File('build/own.xlsx')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    final r = readSheet(bytes);
    expect(r[1], ['A & B <1>', '12.5', 'ₓ "हिंदी"']);
    expect(r[2], ['', '', 'only']);
  });

  test('csv with quotes, BOM and semicolons', () {
    expect(readCsv('\uFEFFa;b\r\n"x;1";"say ""hi"""\r\n'), [
      ['a', 'b'],
      ['x;1', 'say "hi"'],
    ]);
  });

  test('bad stock rows are reported, not guessed', () {
    final (e, errors) = readStockSheet([
      ['Master SKU', 'Type', 'Quantity', 'Inventory Type'],
      ['MS-LOCK1', 'Replace', '5', ''],
      ['MS-LOCK1', 'Replace', '6', ''],
      ['WRONG', '', '5', ''],
      ['MS-LOCK1', 'blah', '5', ''],
      ['MS-LOCK1', '', 'abc', ''],
      ['MS-LOCK1', '', '1', 'maybe'],
    ], stock(), AdjType.add);
    expect(e.length, 1);
    expect(errors.length, 5);
  });

  test('bundle sheet', () {
    final (d, errors) = readBundleSheet([
      ['Bundle SKU', 'Packed Kit', 'Master SKU', 'Quantity'],
      ['NEW', 'Yes', 'MS-LOCK1', '1'],
      ['NEW', '', 'ms-light-mc', '2'],
      ['HALF', '', 'MS-LOCK1', '1'],
      ['HALF', '', 'MISSING', '1'],
      ['LOOP', '', 'MS-C2-M', '1'],
      ['MS-LIGHT-MC', '', 'MS-LOCK1', '1'],
    ], stock());
    expect(d.keys, ['NEW']);
    expect(d['NEW']!['parts'], {'MS-LOCK1': 1, 'MS-LIGHT-MC': 2});
    expect(d['NEW']!['kit'], true);
    expect(errors.length, 3);
  });

  test('listing file: seller SKU and title, help sheet skipped', () {
    final m = readListingFile([
      [
        ['How to fill this file']
      ],
      [
        ['Product Title', 'Seller SKU Id'],
        ['', 'This is the unique id you give to each of your listings here'],
        ['Cable lock', 'LOCK-A'],
        ['Cable lock', 'lock-a'],
        ['', 'LOCK-B'],
      ],
    ]);
    expect(m, {'LOCK-A': 'Cable lock', 'LOCK-B': ''});
    expect(
        readListingFile([
          [
            ['Name']
          ]
        ]),
        isNull);
  });

  test('listing files of Meesho, Etsy and Shopify', () {
    expect(
        readListingFile([
          [
            ['SERIAL NO', 'CATALOG NAME', 'PRODUCT NAME', 'STYLE ID', 'STOCK'],
            ['Row identifier', 'Catalog name', 'Product name', 'Product ID/Style ID', ''],
            ['1', 'Locks', 'Cable Lock', 'BB-Lock-1', 'ALL'],
          ]
        ]),
        {'BB-Lock-1': 'Cable Lock'});
    expect(
        readListingFile([
          [
            ['TITLE', 'VARIATION 1 TYPE', 'SKU'],
            ['Table', 'Size', 'SKU-1,SKU-2'],
          ]
        ]),
        {'SKU-1': 'Table', 'SKU-2': 'Table'});
    expect(
        readListingFile([
          [
            ['Handle', 'Title', 'Variant SKU'],
            ['a', 'Stool', 'A-1'],
            ['a', '', 'A-2'],
          ]
        ]),
        {'A-1': 'Stool', 'A-2': 'Stool'});
  });

  test('old .xls file: all sheets, long shared texts, numbers', () {
    final sheets = readSheets(File('test/fixtures/listing.xls').readAsBytesSync());
    expect(sheets.length, 2);
    final rows = sheets[1];
    expect(rows.length, 601);
    expect(rows[0], ['Product Title', 'Seller SKU Id', 'MRP']);
    for (var i = 1; i <= 600; i++) {
      final wide = i % 7 == 0 ? ' ₹ शीशा' : '';
      expect(rows[i], [
        'Product number $i $wide${'x' * (i % 90)}',
        'oven grill rack-$i',
        i.isEven ? '${i * 10}' : '${i + 0.25}',
      ]);
    }
    expect(readListingFile(sheets)!.length, 600);
    expect(readSheets(File('test/fixtures/small.xls').readAsBytesSync()), [
      [
        ['Seller SKU Id'],
        ['A-1'],
      ]
    ]);
  });

  test('link and shelf sheets', () {
    final (l, le) = readLinkSheet([
      ['Channel SKU', 'Account', 'Master SKU'],
      ['BB-1', 'meesho (x)', 'ms-lock1'],
      ['BB-2', 'Meesho (X)', ''],
      ['BB-3', 'Nope', 'MS-LOCK1'],
    ], ['MS-LOCK1'], ['Meesho (X)']);
    expect(l.single.master, 'MS-LOCK1');
    expect(l.single.account, 'Meesho (X)');
    expect(le.length, 1);
    final (m, me) = readShelfSheet([
      ['Master SKU', 'Shelf'],
      ['MS-LOCK1', 'A1'],
      ['MS-X', 'A1'],
    ], ['MS-LOCK1']);
    expect(m, {'MS-LOCK1': 'A1'});
    expect(me.length, 1);
  });

  test('master sheet: old bundles keep their parts', () {
    final (d, e) = readMskuSheet([
      ['Master SKU', 'Name', 'Cost'],
      ['ms-c2-m', 'Combo', ''],
      ['FRESH', 'New one', '₹12'],
      ['a/b', '', ''],
    ], stock());
    expect(d['MS-C2-M'], {'code': 'MS-C2-M', 'name': 'Combo'});
    expect(d['FRESH']!['cost'], 12);
    expect(d['FRESH']!['parts'], isEmpty);
    expect(e.length, 1);
  });
}
