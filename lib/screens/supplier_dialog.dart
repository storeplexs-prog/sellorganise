import 'dart:async';

import 'package:flutter/material.dart';

import '../data.dart';
import '../expense_logic.dart';

/// A supplier's details, kept in 'suppliers'. Entries point to a supplier by
/// name, so the name of a saved one is not changed here.
const supplierFields = <(String, String)>[
  ('name', 'Supplier name'),
  ('phone', 'Phone'),
  ('gstin', 'GSTIN'),
  ('address', 'Address'),
  ('upi', 'UPI ID'),
  ('bank', 'Bank account / IFSC'),
  ('note', 'Note'),
];

/// Adds a supplier, or changes [old] (its document [id]). Returns what was
/// saved, or null if closed.
Future<Map<String, String>?> editSupplier(BuildContext context,
    {String? id,
    Map<String, dynamic> old = const {},
    List<String> names = const []}) async {
  final typed = {for (final (k, _) in supplierFields) k: s(old[k])};
  var error = '';
  final saved = await showDialog<Map<String, String>>(
      context: context,
      builder: (c) => StatefulBuilder(
          builder: (c, set) => AlertDialog(
                title: Text(id == null ? 'Add supplier' : 'Supplier details'),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      for (final (key, label) in supplierFields)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TextFormField(
                            initialValue: typed[key],
                            readOnly: key == 'name' && id != null,
                            keyboardType: key == 'phone'
                                ? TextInputType.phone
                                : TextInputType.text,
                            decoration: InputDecoration(labelText: label),
                            onChanged: (v) => typed[key] = v.trim(),
                          ),
                        ),
                      if (error.isNotEmpty)
                        Text(error,
                            style: const TextStyle(color: Colors.red)),
                    ]),
                  ),
                ),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Go back')),
                  FilledButton(
                      onPressed: () {
                        final name = typed['name']!;
                        final gstin = typed['gstin']!;
                        final twice = id == null &&
                            names.any((x) =>
                                x.toLowerCase() == name.toLowerCase());
                        if (name.isEmpty) {
                          set(() => error = 'Enter the name.');
                        } else if (twice) {
                          set(() => error = '$name is already saved.');
                        } else if (gstin.isNotEmpty && !gstinOk(gstin)) {
                          set(() => error = 'GSTIN is not correct.');
                        } else {
                          Navigator.pop(c,
                              {...typed, 'gstin': gstin.toUpperCase()});
                        }
                      },
                      child: const Text('Save')),
                ],
              )));
  if (saved == null) return null;
  final doc = id == null ? col('suppliers').doc() : col('suppliers').doc(id);
  unawaited(doc.set(saved).catchError((Object e) {
    debugPrint('Supplier: $e');
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Supplier not saved: $e')));
    }
  }));
  return saved;
}
