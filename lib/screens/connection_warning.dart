import 'package:flutter/material.dart';

import '../data.dart';
import '../team.dart';
import '../ui.dart';
import 'api_screen.dart';

/// The accounts whose sync is failing or has stopped, from what the server
/// last reported. Old reports of removed accounts are left out.
List<String> failingAccounts(
        Iterable<Map<String, dynamic>> reports, DateTime now,
        DateTime? Function(dynamic) time) =>
    [
      for (final r in reports)
        if (time(r['at']) case final at?)
          if (now.difference(at).inHours < 24 &&
              (r['ok'] != true || now.difference(at).inMinutes > 15))
            s(r['account'])
    ];

/// What the last sync found different from the marketplace, one line each.
List<String> mismatches(Iterable<Map<String, dynamic>> reports) => [
      for (final r in reports)
        for (final what in [s(r['mismatch']), s(r['retMismatch'])])
          if (what.isNotEmpty) '${s(r['account'])}: $what'
    ];

/// A red strip on Home while an account is not connected.
class ConnectionWarning extends StatelessWidget {
  const ConnectionWarning({super.key});

  Widget _strip(IconData icon, String title, String text, VoidCallback? tap) =>
      Card(
        color: AppColors.red,
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: Icon(icon, color: Colors.white),
          title: Text(title,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w800)),
          subtitle: Text(text, style: const TextStyle(color: Colors.white)),
          onTap: tap,
        ),
      );

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: col('syncStatus').snapshots(),
        builder: (context, snap) {
          final reports = <Map<String, dynamic>>[
            for (final d in snap.data?.docs ?? const []) d.data()
          ];
          final bad = failingAccounts(reports, DateTime.now(),
              (v) => v?.toDate() as DateTime?);
          final differ = mismatches(reports);
          if (bad.isEmpty && differ.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (bad.isNotEmpty)
                _strip(
                    Icons.link_off,
                    '${bad.join(', ')} not connected',
                    'Its orders are not coming in. Check the API connection.',
                    // Only an admin can change the keys.
                    me?.isAdmin == true
                        ? () => Navigator.push(context,
                            MaterialPageRoute(builder: (_) => const ApiScreen()))
                        : null),
              if (differ.isNotEmpty)
                _strip(Icons.warning_amber, 'Does not match the marketplace',
                    differ.join('\n'), null),
            ],
          );
        },
      );
}
