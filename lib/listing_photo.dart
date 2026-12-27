import 'dart:async';

import 'package:flutter/material.dart';

import 'data.dart';
import 'ims/logic.dart';
import 'photo.dart';
import 'ui.dart';

/// The pictures of channel SKUs, read once and kept up to date.
class ListingPhotos extends ChangeNotifier {
  ListingPhotos._();
  static final one = ListingPhotos._();

  Object? _db;
  final _subs = <StreamSubscription<Object?>>[];
  var _listing = <String, String>{}; // account|sku -> the listing's picture
  var _links = <String, String>{}; // account|sku -> master SKU
  var _masters = <String, String>{}; // master SKU -> picture

  void _listen() {
    if (identical(_db, db)) return;
    _db = db;
    for (final x in _subs) {
      x.cancel();
    }
    _subs.clear();
    // Signed out or not allowed: ask again the next time.
    void lost(Object _) => _db = null;
    _subs.add(col('listingMap').snapshots().listen((got) {
      final listing = <String, String>{}, links = <String, String>{};
      for (final d in got.docs) {
        final x = d.data();
        final key = '${s(x['account'])}|${s(x['sku']).trim()}'.toLowerCase();
        if (s(x['image']).isNotEmpty) listing[key] = s(x['image']);
        if (s(x['master']).isNotEmpty) links[key] = s(x['master']);
      }
      _listing = listing;
      _links = links;
      notifyListeners();
    }, onError: lost));
    _subs.add(col('masterSkus').snapshots().listen((got) {
      _masters = {for (final d in got.docs) d.id: s(d.data()['photo'])};
      notifyListeners();
    }, onError: lost));
  }

  /// The listing's own picture, else the one of its master SKU.
  String of(String account, String sku) {
    _listen();
    final key = '$account|${sku.trim()}'.toLowerCase();
    return _listing[key] ??
        _masters[_links[key] ?? findCode(sku.trim(), _masters.keys)] ??
        '';
  }
}

/// The small picture of one channel SKU.
class ListingPhoto extends StatelessWidget {
  const ListingPhoto(this.account, this.sku, {super.key, this.size = 40});
  final String account, sku;
  final double size;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ListingPhotos.one,
        builder: (context, _) =>
            SkuPhoto(ListingPhotos.one.of(account, sku), size: size),
      );
}
