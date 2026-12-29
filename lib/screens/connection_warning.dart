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

/// A red strip on Home while an account is not connected.
class ConnectionWarning extends StatelessWidget {
  const ConnectionWarning({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: col('syncStatus').snapshots(),
        builder: (context, snap) {
          final bad = failingAccounts(
              [for (final d in snap.data?.docs ?? const []) d.data()],
              DateTime.now(),
              (v) => v?.toDate() as DateTime?);
          if (bad.isEmpty) return const SizedBox.shrink();
          return Card(
            color: AppColors.red,
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: const Icon(Icons.link_off, color: Colors.white),
              title: Text('${bad.join(', ')} not connected',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w800)),
              subtitle: const Text(
                  'Its orders are not coming in. Check the API connection.',
                  style: TextStyle(color: Colors.white)),
              // Only an admin can change the keys.
              onTap: me?.isAdmin == true
                  ? () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const ApiScreen()))
                  : null,
            ),
          );
        },
      );
}
