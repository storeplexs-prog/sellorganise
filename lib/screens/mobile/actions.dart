import '../../data.dart';
import '../../ims/order_logic.dart' show fromApi;
import '../ops_board.dart' show isUpcoming;
import '../returns_page.dart' show returnTab;

/// What the phone's scanner does with a code.
enum ScanMode { find, pack, handover, receive }

/// A parcel whose pack scan must be told to the marketplace first.
bool scanAsksPanel(Map<String, dynamic> o) =>
    fromApi(o) &&
    !isUpcoming(o, DateTime.now()) &&
    (s(o['status']) == 'Pending' || s(o['status']) == 'Ready to ship') &&
    s(o['manifest']).isEmpty;

/// The change a scan makes to one order line, or null when it does not apply.
Map<String, dynamic>? scanChange(ScanMode mode, Map<String, dynamic> o) =>
    switch (mode) {
      ScanMode.find => null,
      ScanMode.pack =>
        s(o['status']) == 'Pending' && !fromApi(o) && !isUpcoming(o, DateTime.now())
            ? {'status': 'Ready to ship'}
            : null,
      // A marketplace says itself when the courier has a parcel.
      ScanMode.handover => s(o['status']) == 'Ready to ship' && !fromApi(o)
          ? {'status': 'Shipped', 'dispatchChecked': true}
          : null,
      ScanMode.receive =>
        returnTab(o) == 'Open' ? {'received': today()} : null,
    };
