import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../team.dart';
import '../widgets.dart';

const _fields = [
  ('name', 'Business name'),
  ('legal', 'Legal name'),
  ('authorizer', 'Authorizer name'),
  ('gstin', 'GSTIN'),
  ('address', 'Address'),
  ('city', 'City'),
  ('state', 'State'),
  ('pin', 'PIN code'),
  ('phone', 'Phone'),
  ('email', 'Email'),
];

/// Null when [v] is empty or shaped like a GSTIN.
String? gstinError(String v) {
  final t = v.trim().toUpperCase();
  if (t.isEmpty ||
      RegExp(r'^\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]$').hasMatch(t)) {
    return null;
  }
  return 'GSTIN has 15 characters, like 07ABCDE1234F1Z5';
}

/// Who the business is: name, GSTIN and address. Admins can change it.
class BusinessForm extends StatefulWidget {
  const BusinessForm({super.key});

  @override
  State<BusinessForm> createState() => _BusinessFormState();
}

class _BusinessFormState extends State<BusinessForm> {
  Blob? _sign;

  final _c = {for (final (k, _) in _fields) k: TextEditingController()};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    col('settings').doc('business').get().then((d) {
      if (!mounted) return;
      setState(() {
        for (final e in _c.entries) {
          e.value.text = '${d.data()?[e.key] ?? ''}';
        }
        final sign = d.data()?['signature'];
        if (sign is Blob) _sign = sign;
        _loaded = true;
      });
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not load: $e');
    });
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickSign() async {
    final f = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Image', extensions: ['png', 'jpg', 'jpeg'])
    ]);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 300 * 1024) {
      return toast(context, 'Choose an image under 300 KB');
    }
    setState(() => _sign = Blob(bytes));
  }

  Future<void> _save() async {
    final bad = gstinError(_c['gstin']!.text);
    if (bad != null) return toast(context, bad);
    try {
      await col('settings').doc('business').set({
        for (final e in _c.entries)
          e.key: e.key == 'gstin'
              ? e.value.text.trim().toUpperCase()
              : e.value.text.trim(),
        if (_sign != null) 'signature': _sign,
      });
      if (mounted) toast(context, 'Saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final edit = canSee('Business details');
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (final (k, label) in _fields)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
              controller: _c[k],
              readOnly: !edit,
              maxLines: k == 'address' ? 3 : 1,
              decoration: InputDecoration(labelText: label)),
        ),
      const Text('Authorised signatory image'),
      const SizedBox(height: 8),
      if (_sign != null)
        Align(
            alignment: Alignment.centerLeft,
            child: Image.memory(_sign!.bytes, height: 80)),
      if (edit) ...[
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
              onPressed: _pickSign,
              icon: const Icon(Icons.upload_file, size: 18),
              label: const Text('Choose file')),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    ]);
  }
}
