import '../../data.dart';
import '../../ims/order_logic.dart' show fromApi;
import '../ops_board.dart' show isUpcoming;
import '../returns_page.dart' show returnTab;

/// What the phone's scanner does with a code.
enum ScanMode { find, pack, handover, receive }

/// The change a scan makes to one order line, or null when it does not apply.
Map<String, dynamic>? scanChange(ScanMode mode, Map<String, dynamic> o) =>
    switch (mode) {
      ScanMode.find => null,
      ScanMode.pack =>
        s(o['status']) == 'Pending' && !fromApi(o) && !isUpcoming(o, DateTime.now())
            ? {'status': 'Ready to ship'}
            : null,
      ScanMode.handover => s(o['status']) == 'Ready to ship'
          ? {'status': 'Shipped', 'dispatchChecked': true}
          : null,
      ScanMode.receive =>
        returnTab(o) == 'Open' ? {'received': today()} : null,
    };
