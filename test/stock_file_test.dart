import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/xlsx.dart';
import 'package:sellorganise/stock_file.dart';

int? qty(String sku) => const {'lock': 7, 'grill & jali': 3}[sku];

void main() {
  test('Flipkart: fills known SKUs, keeps the others', () {
    final f = fillStockFile(
        Uint8List.fromList(utf8.encode(
            '"listing_id","fsn","sku","stock_quantity"\n'
            '"L1","F1","lock","100"\n"L2","F2","other","5"\n')),
        qty);
    final rows = readSheet(f.bytes);
    expect(f.platform, 'Flipkart');
    expect(f.filled, 1);
    expect(f.skipped, ['other']);
    expect(rows[1][3], '7');
    expect(rows[2][3], '5');
  });

  test('Meesho: writes only Your Stock Count', () {
    final f = fillStockFile(
        writeXlsx([
          ['SERIAL NO', 'STYLE ID', 'SYSTEM STOCK COUNT', 'YOUR STOCK COUNT'],
          ['Row identifier', 'Product ID/Style ID', 'Current', 'Edit this'],
          [1, 'lock', 100, ''],
          [2, 'other', 100, ''],
        ]),
        qty);
    final rows = readSheet(f.bytes);
    expect((f.platform, f.filled), ('Meesho', 1));
    expect(f.skipped, ['other']);
    expect(rows[2], ['1', 'lock', '100', '7']);
    expect(rows[3].length, 3);
  });

  test('Amazon: adds linked SKUs under the example row', () {
    final f = fillStockFile(
        writeXlsx([
          ['SKU', 'Channel', 'Quantity'],
          [
            'contribution_sku#1.value',
            'fulfillment_availability#1.fulfillment_channel_code',
            'fulfillment_availability#1.quantity'
          ],
          ['ABC123', 'AMAZON_NA', 152],
        ]),
        qty,
        amazonSkus: ['grill & jali', 'unknown']);
    final rows = readSheet(f.bytes);
    expect((f.platform, f.filled), ('Amazon', 1));
    expect(f.skipped, ['unknown']);
    expect(rows[2].first, 'ABC123');
    expect(rows[3],
        ['grill & jali', 'Fulfillment by Merchant (Default)', '3']);
  });
}
