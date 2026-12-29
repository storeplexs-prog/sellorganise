import 'package:flutter/material.dart';

import '../../team.dart';
import '../../ui.dart';
import '../api_screen.dart';
import '../batch_page.dart';
import '../batch_processing_page.dart';
import '../label_generation_page.dart';
import '../listings_page.dart';
import '../scan_page.dart';
import '../dispatch_page.dart';
import '../expenses_page.dart';
import '../ims/ims_screen.dart';
import '../order_reports_page.dart';
import '../orders_screen.dart';
import '../process_screen.dart';
import '../processor_page.dart';
import '../putaway_page.dart';
import '../report_upload_page.dart';
import '../returns_page.dart';
import '../saved_labels_page.dart';

/// Everything the phone app can open, in groups.
const phoneTools = <(String, List<(String, IconData, Color)>)>[
  ('Orders', [
    ('Panel Reports', Icons.upload_file_outlined, AppColors.primary),
    ('All Orders', Icons.shopping_bag_outlined, AppColors.blue),
    ('Shipments', Icons.local_shipping_outlined, AppColors.amber),
    ('Auto Processor', Icons.bolt_outlined, AppColors.violet),
    ('Picklists', Icons.checklist_outlined, AppColors.green),
    ('Manifests', Icons.receipt_long_outlined, AppColors.blue),
    ('Dispatch Verification', Icons.fact_check_outlined, AppColors.amber),
    ('Label Generation', Icons.label_outline, AppColors.blue),
    ('Batch Processing', Icons.layers_outlined, AppColors.violet),
    ('Saved Labels', Icons.print_outlined, AppColors.violet),
    ('Scan & Pack', Icons.qr_code_scanner, AppColors.primary),
    ('Pack Verification', Icons.verified_outlined, AppColors.green),
  ]),
  ('Stock', [
    ('Inventory', Icons.warehouse_outlined, AppColors.primary),
    ('Stock Files', Icons.sync_alt, AppColors.blue),
    ('Update Inventory', Icons.edit_note_outlined, AppColors.green),
    ('Low Stock', Icons.warning_amber_outlined, AppColors.red),
    ('Inventory Adjustment Logs', Icons.history, AppColors.blue),
    ('Kit Production', Icons.handyman_outlined, AppColors.amber),
    ('Shelf Mapping', Icons.grid_view_outlined, AppColors.violet),
    ('Bins', Icons.inbox_outlined, AppColors.green),
    ('Inventory Planning', Icons.event_note_outlined, AppColors.blue),
  ]),
  ('Products', [
    ('Products', Icons.sell_outlined, AppColors.primary),
    ('Bundles', Icons.all_inbox_outlined, AppColors.violet),
    ('Link Channel SKUs', Icons.link, AppColors.green),
    ('Product Category', Icons.category_outlined, AppColors.amber),
  ]),
  ('Channels', [
    ('Channels', Icons.hub_outlined, AppColors.primary),
    ('Listings', Icons.view_list_outlined, AppColors.blue),
  ]),
  ('Money', [
    ('Purchases & Expenses', Icons.receipt_long_outlined, AppColors.green),
  ]),
  ('Returns and reports', [
    ('Channel Returns', Icons.assignment_return_outlined, AppColors.red),
    ('Putaway', Icons.move_to_inbox_outlined, AppColors.green),
    ('Order Reports', Icons.insert_chart_outlined, AppColors.blue),
    ('Reports Dashboard', Icons.pie_chart_outline, AppColors.violet),
  ]),
];

/// Which part of the app a tool belongs to.
String partOf(String tool) => switch (tool) {
      'Panel Reports' || 'Stock Files' => 'Upload',
      'Channel Returns' || 'Putaway' => 'Returns',
      'Order Reports' || 'Reports Dashboard' => 'Reports',
      'Products' || 'Bundles' || 'Link Channel SKUs' || 'Product Category' =>
        'Products',
      'All Orders' ||
      'Shipments' ||
      'Auto Processor' ||
      'Picklists' ||
      'Manifests' ||
      'Dispatch Verification' ||
      'Saved Labels' ||
      'Scan & Pack' ||
      'Pack Verification' ||
      'Batch Processing' ||
      'Label Generation' =>
        'Orders',
      'Channels' => 'Channels',
      'Purchases & Expenses' => 'Purchases & Expenses',
      'Listings' => 'Listings',
      _ => 'Inventory',
    };

bool canSeeTool(String tool) => canSee(partOf(tool));

/// The tools on the phone's first screen.
const phoneShortcuts = [
  'Inventory',
  'Update Inventory',
  'Low Stock',
  'All Orders',
  'Channel Returns',
  'Auto Processor',
  'Saved Labels',
  'Link Channel SKUs',
];

Widget phonePage(BuildContext context, String name) => switch (name) {
      'Panel Reports' => const ReportUploadPage(),
      'All Orders' => const OrdersScreen(),
      'Shipments' => const ProcessScreen(embedded: true),
      'Auto Processor' => const ProcessorPage(),
      'Picklists' => const BatchPage(manifests: false),
      'Manifests' => const BatchPage(manifests: true),
      'Dispatch Verification' => const DispatchPage(),
      'Channels' => const ApiScreen(embedded: true),
      'Listings' => const ListingsPage(),
      'Saved Labels' => const SavedLabelsPage(),
      'Scan & Pack' => const ScanPage(verify: false),
      'Pack Verification' => const ScanPage(verify: true),
      'Batch Processing' => const BatchProcessingPage(),
      'Label Generation' => const LabelGenerationPage(),
      'Channel Returns' => const ReturnsPage(),
      'Putaway' => const PutawayPage(),
      'Purchases & Expenses' => const ExpensesPage(),
      'Order Reports' => const OrderReportsPage(),
      _ => ImsScreen(page: name, onPage: (p) => openPhoneTool(context, p)),
    };

void openPhoneTool(BuildContext context, String name) => Navigator.push(
    context,
    MaterialPageRoute(
        builder: (c) => Scaffold(
            appBar: AppBar(title: Text(name)),
            body: SafeArea(child: phonePage(c, name)))));

/// Coloured tiles, four in a row.
class ToolGrid extends StatelessWidget {
  const ToolGrid(this.names, {super.key});
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final all = {
      for (final g in phoneTools)
        for (final t in g.$2) t.$1: t
    };
    return LayoutBuilder(builder: (context, box) {
      final wide = (box.maxWidth - 24) / 4;
      return Wrap(spacing: 8, runSpacing: 12, children: [
        for (final name in names)
          SizedBox(
            width: wide,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => openPhoneTool(context, name),
              child: Column(children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                      color: all[name]!.$3.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(17)),
                  child: Icon(all[name]!.$2, color: all[name]!.$3, size: 26),
                ),
                const SizedBox(height: 6),
                Text(
                    name
                        .replaceAll('Inventory Adjustment Logs', 'Stock Logs')
                        .replaceAll('Update Inventory', 'Update Stock')
                        .replaceAll('Link Channel SKUs', 'Link SKUs')
                        .replaceAll('Reports Dashboard', 'Reports')
                        .replaceAll('Purchases & Expenses', 'Kharcha'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11.5,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text)),
              ]),
            ),
          ),
      ]);
    });
  }
}
