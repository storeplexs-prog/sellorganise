import 'package:flutter/material.dart';

import '../../team.dart';
import '../../ui.dart';
import '../flipkart_labels.dart';
import '../return_otc.dart';
import '../saved_labels_page.dart';
import '../scan_page.dart';

void _open(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));

/// Both halves of a Flipkart return handover, in order.
void _returnOtc(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (title, sub, icon, end) in const [
            ('Start OTC', 'When the delivery boy arrives',
                Icons.play_circle_outline_rounded, false),
            ('End OTC', 'After every parcel is with you',
                Icons.check_circle_outline_rounded, true),
          ])
            ListTile(
              leading: Icon(icon, color: AppColors.amber, size: 32),
              title: Text(title,
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(sub),
              onTap: () {
                Navigator.pop(sheet);
                showReturnOtc(context, end: end);
              },
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );

/// Big buttons for the things done while the courier is waiting.
class FlipkartHub extends StatelessWidget {
  const FlipkartHub({super.key});

  @override
  Widget build(BuildContext context) {
    final tiles = <(String, String, IconData, Color, VoidCallback)>[
      if (canSee('Orders')) ...[
        (
          'Labels',
          'Pack, download, print',
          Icons.print_rounded,
          AppColors.primary,
          () => _open(context, const FlipkartLabelsPage())
        ),
        (
          'Pickup OTP',
          'For new orders',
          Icons.local_shipping_rounded,
          AppColors.green,
          () => showPickupOtc(context)
        ),
      ],
      if (canSee('Returns'))
        (
          'Return OTC',
          'Start and end',
          Icons.assignment_return_rounded,
          AppColors.amber,
          () => _returnOtc(context)
        ),
      if (canSee('Orders'))
        (
          'Pack verification',
          'Scan each item',
          Icons.fact_check_rounded,
          AppColors.blue,
          () => _open(
              context,
              Scaffold(
                  appBar: AppBar(title: const Text('Pack verification')),
                  body: const ScanPage(verify: true)))
        ),
    ];
    if (tiles.isEmpty) return const SizedBox();
    return AppCard(
      title: 'Courier and packing',
      child: LayoutBuilder(builder: (context, box) {
        final wide = (box.maxWidth - 10) / 2;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final t in tiles)
            SizedBox(
              width: wide,
              child: Material(
                color: t.$4.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: t.$5,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(t.$3, color: t.$4, size: 30),
                          const SizedBox(height: 10),
                          Text(t.$1,
                              style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.text)),
                          Text(t.$2,
                              style: const TextStyle(
                                  fontSize: 11.5, color: AppColors.muted)),
                        ]),
                  ),
                ),
              ),
            ),
        ]);
      }),
    );
  }
}

/// Above the label sorter: labels that need no file.
class LabelShortcuts extends StatelessWidget {
  const LabelShortcuts({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Row(children: [
          Expanded(
            child: FilledButton.icon(
                onPressed: () => _open(context, const FlipkartLabelsPage()),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('From Flipkart')),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
                onPressed: () => _open(
                    context,
                    Scaffold(
                        appBar: AppBar(title: const Text('Saved Labels')),
                        body: const SavedLabelsPage())),
                icon: const Icon(Icons.history_rounded, size: 18),
                label: const Text('Print again')),
          ),
        ]),
      );
}
