import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data.dart';
import '../expense_files.dart';
import '../bill_read.dart';
import '../expense_logic.dart';
import '../expense_zip.dart';
import '../expense_stock.dart';
import '../ocr/read.dart';
import '../ims/files.dart';
import '../ims/logic.dart'
    show AdjType, Entry, Msku, Plan, planEntries;
import '../ims/store.dart' show myName, saveChanges;
import '../popup.dart';
import '../team.dart';
import '../ui.dart';
import '../widgets.dart';
import 'ims/common.dart';
import 'packaging_tab.dart';
import 'pick_one.dart';
import 'supplier_dialog.dart';

/// The one entry kept on this device until the database has it.
const _draftKey = 'expenseDraft';

const _tabs = [
  'All Entries',
  'Suppliers',
  'Packaging',
  'Pending',
  'Reports'
];

/// A phone, or a window as narrow as one: its own layout.
bool _narrow(BuildContext context) => MediaQuery.sizeOf(context).width < 600;

/// Staff may only ask for their own entries (firestore.rules).
Query<Map<String, dynamic>> get _purchases => me?.isAdmin == false
    ? col('purchases').where('byEmail', isEqualTo: me!.email)
    : col('purchases');

/// The phone's "+ Add Kharcha": the camera for the bill, then the form.
void addKharcha(BuildContext context) => Navigator.push(context,
    MaterialPageRoute(builder: (_) => const ExpenseForm(camera: true)));

class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key});

  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  String _tab = _tabs.first;
  String _q = '', _type = '', _status = '', _bill = '', _mode = '';
  String _supplier = '';
  DateTimeRange? _days;
  String _month = today().substring(0, 7);
  Map<String, dynamic>? _draft;
  bool _filters = false;

  @override
  void initState() {
    super.initState();
    _readDraft();
  }

  Future<void> _readDraft() async {
    try {
      final t = (await SharedPreferences.getInstance()).getString(_draftKey);
      if (mounted) {
        setState(() => _draft =
            t == null ? null : jsonDecode(t) as Map<String, dynamic>);
      }
    } catch (e) {
      debugPrint('Expense draft: $e');
    }
  }

  Future<void> _open(List<Doc> all,
      {String? id, Map<String, dynamic>? entry}) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ExpenseForm(
                id: id,
                entry: entry,
                others: [for (final d in all) (d.id, d.data())])));
    await _readDraft();
  }

  @override
  Widget build(BuildContext context) => QueryList(
        query: _purchases,
        builder: (context, docs) {
          final all = [...docs]..sort((a, b) =>
              s(b.data()['date']).compareTo(s(a.data()['date'])));
          final live = [
            for (final d in all)
              if (d.data()['cancelled'] != true) d
          ];
          final now = DateTime.now();
          final unpaid = [
            for (final d in live)
              if (balanceOf(d.data()) > 0) d
          ];
          final noBill = [
            for (final d in live)
              if (billMissing(d.data())) d
          ];
          final noProof = [
            for (final d in live)
              if (proofMissing(d.data())) d
          ];
          return ListView(padding: const EdgeInsets.only(bottom: 90), children: [
            ToolBar(children: [
              TabChips(
                  tabs: {
                    for (final t in _tabs)
                      t: t == 'Pending'
                          ? {
                              for (final d in [...unpaid, ...noBill, ...noProof])
                                d.id
                            }.length
                          : null
                  },
                  value: _tab,
                  onChanged: (v) => setState(() => _tab = v)),
              if (_narrow(context))
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton.icon(
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: const Text('Add Kharcha',
                          style: TextStyle(fontSize: 17)),
                      onPressed: () => addKharcha(context)),
                )
              else
                FilledButton.icon(
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add New'),
                    onPressed: () => _open(all)),
            ]),
            if (_draft != null)
              RowCard(
                title: 'Unsaved entry on this device',
                subtitle: '${_draft!['entry']['supplier'] ?? ''} '
                    '${rs(n(_draft!['entry']['total']))}',
                right: [
                  FilledButton(
                      onPressed: () => _open(all,
                          id: s(_draft!['id']),
                          entry: Map<String, dynamic>.from(
                              _draft!['entry'] as Map)),
                      child: const Text('Open and save')),
                ],
              ),
            ...switch (_tab) {
              'Suppliers' => [_suppliers(live)],
              'Packaging' => [const PackagingTab()],
              'Pending' => [
                  if (unpaid.isEmpty && noBill.isEmpty && noProof.isEmpty)
                    const EmptyNote('Nothing is pending.'),
                  if (unpaid.isNotEmpty) _head('To pay'),
                  for (final d in [...unpaid]..sort((a, b) =>
                      s(a.data()['dueDate'])
                          .compareTo(s(b.data()['dueDate']))))
                    _card(d, all, late: dueSoon(d.data(), now)),
                  if (noBill.isNotEmpty) _head('Bill missing'),
                  for (final d in noBill) _card(d, all),
                  if (noProof.isNotEmpty) _head('Payment screenshot missing'),
                  for (final d in noProof) _card(d, all),
                ],
              'Reports' => _reports(all),
              _ => _entries(all),
            },
          ]);
        },
      );

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Text(t,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      );

  List<Widget> _entries(List<Doc> all) {
    Map<String, String> choices(String first, List<String> values) =>
        {'': first, for (final v in values) v: v};
    final shown = all.where((d) {
      final e = d.data();
      if (_type.isNotEmpty && e['type'] != _type) return false;
      if (_status.isNotEmpty && payStatus(e) != _status) return false;
      if (_bill.isNotEmpty && e['billType'] != _bill) return false;
      if (_mode.isNotEmpty &&
          !paymentsOf(e).any((p) => p['mode'] == _mode)) {
        return false;
      }
      if (_supplier.isNotEmpty && s(e['supplier']) != _supplier) return false;
      final days = _days;
      if (days != null &&
          (s(e['date']).compareTo(_day(days.start)) < 0 ||
              s(e['date']).compareTo(_day(days.end)) > 0)) {
        return false;
      }
      return _q.isEmpty ||
          expenseRow(e).join(' ').toLowerCase().contains(_q);
    }).toList();
    return [
      ToolBar(children: [
        SearchBox(
            hint: 'Supplier, item, invoice, UTR, date',
            onChanged: (v) => setState(() => _q = v)),
        if (_narrow(context))
          TextButton.icon(
              onPressed: () => setState(() => _filters = !_filters),
              icon: const Icon(Icons.tune, size: 18),
              label: Text(_filters ? 'Hide filters' : 'Filters')),
        if (!_narrow(context) || _filters) ...[
        Drop<String>(
            width: 180,
            label: 'Type',
            value: _type,
            items: choices('All types', expenseTypes),
            onChanged: (v) => setState(() => _type = v)),
        Drop<String>(
            width: 160,
            label: 'Status',
            value: _status,
            items: choices('All', ['Paid', 'Partly Paid', 'Unpaid']),
            onChanged: (v) => setState(() => _status = v)),
        Drop<String>(
            width: 170,
            label: 'Bill',
            value: _bill,
            items: {'': 'All bills', gstBill: 'GST', cashBill: 'Without GST'},
            onChanged: (v) => setState(() => _bill = v)),
        Drop<String>(
            width: 170,
            label: 'Payment mode',
            value: _mode,
            items: choices('All modes', payModes),
            onChanged: (v) => setState(() => _mode = v)),
        Drop<String>(
            width: 200,
            label: 'Supplier',
            value: _supplier,
            items: choices(
                'All suppliers',
                {
                  if (_supplier.isNotEmpty) _supplier,
                  for (final d in all)
                    if (s(d.data()['supplier']).isNotEmpty)
                      s(d.data()['supplier'])
                }.toList()
                  ..sort()),
            onChanged: (v) => setState(() => _supplier = v)),
        TextButton.icon(
            icon: const Icon(Icons.date_range, size: 18),
            label: Text(_days == null
                ? 'All dates'
                : '${_day(_days!.start)} to ${_day(_days!.end)}'),
            onPressed: () async {
              final got = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(DateTime.now().year + 1, 12, 31),
                  initialDateRange: _days);
              if (got != null && mounted) setState(() => _days = got);
            }),
        if (_days != null)
          IconButton(
              tooltip: 'All dates',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() => _days = null)),
        BusyButton(
          outlined: true,
          icon: Icons.download,
          label: 'Excel',
          onPressed: shown.isEmpty
              ? null
              : () => giveSheet(context, 'kharcha-${today()}.xlsx', [
                    expenseHeader,
                    for (final d in shown) expenseRow(d.data())
                  ]),
        ),
        ],
      ]),
      if (shown.isEmpty) const EmptyNote('No entries here.'),
      for (final d in shown) _card(d, all),
    ];
  }

  String _day(DateTime d) => d.toIso8601String().substring(0, 10);

  /// Every bill must come down, or no ZIP: a CA must not get a short one.
  Future<void> _toCa(List<Map<String, dynamic>> entries) async {
    final month = _month;
    final files = <String, Uint8List>{};
    for (final b in caBills(entries)) {
      try {
        final got = await FirebaseStorage.instance
            .ref('${b.file['path']}')
            .getData(maxFileBytes)
            .timeout(const Duration(seconds: 40));
        if (got == null) throw 'empty file';
        files[b.name] = got;
      } catch (e) {
        if (mounted) {
          toast(context, 'ZIP not made: could not get ${b.name}. $e');
        }
        return;
      }
    }
    if (!mounted) return;
    await giveFile(
        context, 'CA_$month.zip', caZip(month, entries, files));
  }

  Widget _card(Doc d, List<Doc> all, {bool late = false}) {
    final e = d.data();
    final cancelled = e['cancelled'] == true;
    final status = payStatus(e);
    return RowCard(
      onTap: () => _open(all, id: d.id, entry: e),
      title: s(e['supplier']).isEmpty ? s(e['type']) : s(e['supplier']),
      subtitle: [
        s(e['date']),
        s(e['type']),
        if (s(e['category']).isNotEmpty) s(e['category']),
        if (s(e['invoiceNo']).isNotEmpty) 'Inv ${e['invoiceNo']}',
      ].join(' · '),
      under: Wrap(spacing: 6, children: [
        if (cancelled)
          Pill('Cancelled: ${e['cancelReason']}', AppColors.red)
        else
          Pill(
              status,
              status == 'Paid'
                  ? AppColors.green
                  : late
                      ? AppColors.red
                      : AppColors.amber),
        if (!cancelled && balanceOf(e) > 0)
          Pill('Due ${e['dueDate']}', late ? AppColors.red : AppColors.muted),
        if (e['billType'] == gstBill) Pill('GST', AppColors.blue),
        if (billMissing(e)) Pill('No bill', AppColors.amber),
        if (proofMissing(e)) Pill('No screenshot', AppColors.amber),
        if (d.metadata.hasPendingWrites)
          Pill('Waiting to upload', AppColors.amber),
      ]),
      right: [
        Figure('Total', rs(n(e['total']))),
        Figure('Balance', rs(cancelled ? 0 : balanceOf(e))),
      ],
    );
  }

  Widget _suppliers(List<Doc> live) => QueryList(
        query: col('suppliers'),
        builder: (context, docs) {
          final due = monthTotals([for (final d in live) d.data()], _month).due;
          final names = [for (final d in docs) s(d.data()['name'])];
          return Column(children: [
            ToolBar(children: [
              FilledButton.icon(
                  icon: const Icon(Icons.person_add_alt, size: 18),
                  label: const Text('Add supplier'),
                  onPressed: () => editSupplier(context, names: names)),
            ]),
            if (docs.isEmpty) const EmptyNote('No suppliers yet.'),
            for (final x in docs)
              RowCard(
                onTap: () =>
                    editSupplier(context, id: x.id, old: x.data()),
                title: s(x.data()['name']),
                subtitle: [
                  for (final k in ['phone', 'gstin', 'upi', 'address'])
                    if (s(x.data()[k]).isNotEmpty) s(x.data()[k])
                ].join(' · '),
                right: [
                  Figure('To pay', rs(due[s(x.data()['name'])] ?? 0)),
                ],
              ),
          ]);
        },
      );

  List<Widget> _reports(List<Doc> all) {
    final months = {
      today().substring(0, 7),
      for (final d in all)
        if (s(d.data()['date']).length >= 7) s(d.data()['date']).substring(0, 7)
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    final t = monthTotals([for (final d in all) d.data()], _month);
    final mine = [
      for (final d in all)
        if (s(d.data()['date']).startsWith(_month)) d
    ];
    return [
      ToolBar(children: [
        Drop<String>(
            width: 160,
            label: 'Month',
            value: _month,
            items: {for (final m in months) m: m},
            onChanged: (v) => setState(() => _month = v)),
        BusyButton(
          outlined: true,
          icon: Icons.download,
          label: 'Excel for this month',
          onPressed: mine.isEmpty
              ? null
              : () => giveSheet(context, 'kharcha-$_month.xlsx', [
                    expenseHeader,
                    for (final d in mine) expenseRow(d.data())
                  ]),
        ),
        BusyButton(
          icon: Icons.folder_zip_outlined,
          label: 'Send to CA (ZIP)',
          onPressed: mine.isEmpty
              ? null
              : () => _toCa([for (final d in mine) d.data()]),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(spacing: 4, runSpacing: 4, children: [
          for (final (label, value, icon) in [
            ('Stock', t.stock, Icons.inventory_2_outlined),
            ('Packaging', t.packaging, Icons.all_inbox_outlined),
            ('Other expenses', t.other, Icons.receipt_long),
            ('GST on bills', t.gst, Icons.percent),
            ('Paid in cash', t.cash, Icons.payments_outlined),
            ('Paid online', t.online, Icons.account_balance_outlined),
          ])
            StatCard(label: label, value: rs(value), icon: icon),
        ]),
      ),
      for (final d in t.due.entries)
        RowCard(title: d.key, right: [Figure('To pay', rs(d.value))]),
    ];
  }
}

/// Add or change one entry. [others] are used for the duplicate warning.
class ExpenseForm extends StatefulWidget {
  const ExpenseForm(
      {super.key,
      this.id,
      this.entry,
      this.others = const [],
      this.camera = false});

  /// Open the camera for the bill first (the phone's quick button).
  final bool camera;
  final String? id;
  final Map<String, dynamic>? entry;
  final List<(String, Map<String, dynamic>)> others;

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  late final Map<String, dynamic> _e;
  late final List<Map<String, dynamic>> _items, _payments, _bills;

  /// Chosen but not uploaded yet: for the bill, and for each payment.
  final List<NewFile> _newBills = [];
  final Map<Map<String, dynamic>, List<NewFile>> _newProofs = Map.identity();
  final List<String> _removed = [];
  bool _uploadFailed = false;
  late List<(String, Map<String, dynamic>)> _others;
  List<String> _suppliers = const [];
  /// Saved details by name, and a count that redraws a filled-in box.
  final Map<String, (String, Map<String, dynamic>)> _saved = {};
  int _filled = 0;

  /// Photos already read, how many are being read, and what was filled in.
  final Set<NewFile> _read = Set.identity();
  int _reading = 0;
  String _readNote = '';
  String _myGstin = '';
  /// Single products in Inventory: (SKU, name). A bundle is not bought.
  List<(String, String)> _products = const [];
  List<String> _categories = expenseCategories;
  List<String> _errors = const [];
  bool _busy = false;
  late final bool _isNew =
      widget.id == null || !widget.others.any((o) => o.$1 == widget.id);
  late final String _id = (widget.id ?? '').isEmpty
      ? col('purchases').doc().id
      : widget.id!;

  @override
  void initState() {
    super.initState();
    _e = {
      'type': stockType,
      'date': today(),
      'billType': cashBill,
      ...?widget.entry
    };
    _items = [
      for (final x in (_e['items'] as List? ?? const []))
        Map<String, dynamic>.from(x as Map)
    ];
    if (_items.isEmpty) _items.add({});
    _payments = paymentsOf(_e);
    _bills = filesOf(_e['bills']);
    _others = widget.others;
    _load();
    if (widget.camera) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _takeBill());
    }
  }

  Future<void> _takeBill() async {
    final got = await takePhoto(context);
    if (got != null && mounted) {
      setState(() => _newBills.add(got));
      _readNew();
    }
  }

  /// Reads new bill photos (GST bill) and payment screenshots (UPI, bank...)
  /// and fills only the boxes that are still empty.
  Future<void> _readNew() async {
    if (!canReadText) return;
    final jobs = <(NewFile, Map<String, dynamic>?)>[
      if (_e['billType'] == gstBill)
        for (final f in _newBills) (f, null),
      for (final p in _payments)
        if (refModes.contains(p['mode']))
          for (final f in _newProofs[p] ?? const <NewFile>[]) (f, p),
    ];
    for (final (file, payment) in jobs) {
      if (file.type == 'application/pdf' || !_read.add(file)) continue;
      setState(() => _reading++);
      var note = '';
      try {
        final text = await readText(file.bytes);
        if (!mounted) return;
        note = payment == null ? _fillBill(text) : _fillUtr(payment, text);
      } catch (e) {
        debugPrint('Read: $e');
        note = 'The photo could not be read. Type the details.';
      }
      if (!mounted) return;
      setState(() {
        _reading--;
        _readNote = note;
      });
    }
  }

  bool _empty(Map<String, dynamic> m, String k) =>
      s(m[k]).isEmpty || m[k] == 0;

  String _fillUtr(Map<String, dynamic> payment, String text) {
    final utr = readUtr(text);
    if (utr == null) return 'UTR was not clear in the photo. Type it.';
    if (!_empty(payment, 'ref')) return '';
    payment['ref'] = utr;
    _filled++;
    return 'UTR $utr read from the screenshot. Check it before saving.';
  }

  String _fillBill(String text) {
    final got = readBill(text, myGstin: _myGstin);
    const names = {
      'gstin': 'GSTIN',
      'invoiceNo': 'invoice number',
      'invoiceDate': 'invoice date',
      'taxable': 'taxable amount',
      'cgst': 'CGST',
      'sgst': 'SGST',
      'igst': 'IGST',
      'roundOff': 'round-off',
      'total': 'total',
    };
    final filled = <String>[];
    for (final k in names.keys) {
      if (got[k] == null || !_empty(_e, k)) continue;
      _e[k] = got[k];
      filled.add(names[k]!);
    }
    if (got['myGstin'] == true) _e['myGstin'] = true;
    // A saved supplier with this GSTIN gives the name too.
    if (s(_e['supplier']).isEmpty && got['gstin'] != null) {
      for (final x in _saved.entries) {
        if (s(x.value.$2['gstin']) == got['gstin']) {
          _e['supplier'] = x.key;
          filled.add('supplier');
          break;
        }
      }
    }
    if (filled.isEmpty) return 'Nothing clear to read in the photo.';
    _filled++;
    return 'Read from the photo: ${filled.join(', ')}. Check before saving.';
  }

  Future<void> _load() async {
    try {
      final got = await col('suppliers').get();
      final cats = await col('settings').doc('expenses').get();
      final skus = await col('masterSkus').get();
      final firm = await col('settings').doc('business').get();
      _myGstin = s(firm.data()?['gstin']);
      // Opened from the home button: read the entries for the duplicate check.
      final old = widget.camera ? await _purchases.get() : null;
      if (!mounted) return;
      setState(() {
        if (old != null) {
          _others = [for (final d in old.docs) (d.id, d.data())];
        }
        _suppliers = [for (final d in got.docs) s(d.data()['name'])];
        for (final d in got.docs) {
          _saved[s(d.data()['name'])] = (d.id, d.data());
        }
        _products = [
          for (final m in skus.docs.map((d) => Msku.fromMap(d.id, d.data())))
            if (m.active && m.parts.isEmpty) (m.code, m.name)
        ]..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
        _categories = {
          ...expenseCategories,
          for (final c in (cats.data()?['categories'] as List? ?? const []))
            '$c'
        }.toList();
      });
    } catch (e) {
      debugPrint('Expense lists: $e');
    }
  }

  /// The entry as typed, ready to check and save.
  Map<String, dynamic> get _entry {
    final stocked = _e['type'] != otherType;
    num number(Object? v) => n('${v ?? ''}'.replaceAll(',', ''));
    final gst = _e['billType'] == gstBill;
    return {
      'type': _e['type'],
      'category': _e['type'] == otherType ? s(_e['category']).trim() : '',
      'date': s(_e['date']),
      'supplier': s(_e['supplier']).trim(),
      'note': s(_e['note']).trim(),
      'items': [
        if (stocked)
          for (final i in _items)
            if (s(i['name']).trim().isNotEmpty || number(i['qty']) != 0)
              {
                'name': s(i['name']).trim(),
                'qty': number(i['qty']),
                'rate': number(i['rate']),
              }
      ],
      'total': number(_e['total']),
      'billType': _e['billType'],
      for (final k in ['gstin', 'invoiceNo', 'invoiceDate'])
        k: gst ? s(_e[k]).trim() : '',
      for (final k in ['taxable', 'cgst', 'sgst', 'igst', 'roundOff'])
        k: gst ? number(_e[k]) : 0,
      'myGstin': gst && _e['myGstin'] == true,
      'bills': [..._bills],
      'noBillReason': _bills.isEmpty && _newBills.isEmpty
          ? s(_e['noBillReason']).trim()
          : '',
      'payments': [
        for (final p in _payments)
          {
            ...p,
            'amount': number(p['amount']),
            'proofs': filesOf(p['proofs']),
          }
      ],
      'dueDate': s(_e['dueDate']),
      'stockAdd': _e['type'] == stockType && _e['stockAdd'] == true,
    };
  }

  /// "Add to IMS stock?", asked once. False if the person goes back.
  Future<bool> _askStock() async {
    if (_e['type'] != stockType || _e['stockAdd'] != null) return true;
    final entry = _entry..['stockAdd'] = true;
    final codes = {
      for (final p in _products) p.$1.toLowerCase(): p.$1,
    };
    final add = imsWanted(entry, codes);
    if (add.isEmpty) return true;
    final missing = notInInventory(entry, codes);
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('Add to IMS stock?'),
              content: Text([
                for (final e in add.entries) '${e.key}  +${e.value}',
                if (missing.isNotEmpty)
                  '\nNot in Inventory, so not added: ${missing.join(', ')}',
              ].join('\n')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('No, only save')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Yes, add')),
              ],
            ));
    if (yes == null || !mounted) return false;
    setState(() => _e['stockAdd'] = yes);
    return true;
  }

  /// What this save has to move in stock, against what the saved entry has
  /// already added.
  Future<
      ({
        Plan? plan,
        Map<String, num> ims,
        Map<String, num> pack,
        Map<String, num> packMove,
        Map<String, String> names
      })> _stockMove(Map<String, dynamic> after) async {
    var old = <String, dynamic>{};
    if (!_isNew) {
      final ref = col('purchases').doc(_id);
      try {
        old = (await ref.get().timeout(const Duration(seconds: 8))).data() ?? {};
      } catch (_) {
        old = (await ref.get(const GetOptions(source: Source.cache))).data() ??
            {};
      }
    }
    final hadIms = readQty(old['stockAdded']);
    var masters = <String, Msku>{};
    if (hadIms.isNotEmpty || after['stockAdd'] == true) {
      final got = await col('masterSkus').get();
      for (final d in got.docs) {
        final m = Msku.fromMap(d.id, d.data());
        masters[m.code] = m;
      }
    }
    final ims = imsWanted(after, {
      for (final m in masters.values)
        if (m.parts.isEmpty) m.code.toLowerCase(): m.code
    });
    final move = qtyChange(hadIms, ims);
    final note = [
      s(after['supplier']),
      if (s(after['invoiceNo']).isNotEmpty) 'Inv ${after['invoiceNo']}',
    ].join(' ').trim();
    final pack = packWanted(after);
    return (
      plan: move.isEmpty
          ? null
          : planEntries([
              for (final e in move.entries)
                Entry(e.value > 0 ? AdjType.add : AdjType.remove, e.key,
                    e.value.abs(),
                    note: note)
            ], masters),
      ims: ims,
      pack: pack,
      packMove: qtyChange(readQty(old['packAdded']), pack),
      names: {
        for (final x in (after['items'] as List? ?? const []))
          '${(x as Map)['name']}'.toLowerCase(): '${x['name']}'
      },
    );
  }

  Future<bool> _ask(String title, String action) async =>
      await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                content: Text(title),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Go back')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(action)),
                ],
              )) ??
      false;

  /// Uploads what was chosen. Each file that gets through is moved to the
  /// saved ones, so trying again does not send it twice.
  Future<void> _upload() async {
    final owner = widget.entry?['byEmail'] ?? me?.email ?? '';
    Future<void> send(List<NewFile> from, void Function(Map<String, dynamic>) keep) async {
      while (from.isNotEmpty) {
        keep(await uploadFile('$owner', _id, from.first));
        from.removeAt(0);
      }
    }

    await send(_newBills, _bills.add);
    for (final p in _payments) {
      await send(_newProofs[p] ?? [],
          (f) => p['proofs'] = [...filesOf(p['proofs']), f]);
    }
  }

  Future<void> _save(
      {Map<String, dynamic> extra = const {}, bool skipFiles = false}) async {
    var entry = _entry;
    final errors = expenseProblems(entry, billFiles: _newBills.length);
    setState(() => _errors = errors);
    if (errors.isNotEmpty && extra.isEmpty) return;
    final twice = duplicateOf(entry, _others, id: _id);
    if (twice != null &&
        extra.isEmpty &&
        !await _ask('$twice\nSave it anyway?', 'Save anyway')) {
      return;
    }
    // A UPI, bank, card or cheque payment is asked for its screenshot.
    final noShot = _payments.any((p) =>
        refModes.contains(p['mode']) &&
        filesOf(p['proofs']).isEmpty &&
        (_newProofs[p] ?? const []).isEmpty);
    if (noShot &&
        extra.isEmpty &&
        !skipFiles &&
        !await _ask('Payment screenshot is not added.\nSave without it?',
            'Save without it')) {
      return;
    }
    if (extra.isEmpty) {
      if (!await _askStock()) return;
      entry = _entry;
    }
    setState(() {
      _busy = true;
      _uploadFailed = false;
    });
    try {
      // Kept on this device first, so nothing typed can be lost.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _draftKey, jsonEncode({'id': _id, 'entry': entry}));
      if (extra.isEmpty && !skipFiles) {
        try {
          await _upload();
        } catch (e) {
          debugPrint('Upload: $e');
          if (mounted) {
            setState(() {
              _busy = false;
              _uploadFailed = true;
              _errors = [
                'A file did not upload, so the entry is not saved yet. '
                    'Press Save to try again, or save without the files.'
              ];
            });
          }
          return;
        }
        entry = _entry;
        await prefs.setString(
            _draftKey, jsonEncode({'id': _id, 'entry': entry}));
      }
      final what = extra['cancelled'] == true
          ? 'Cancelled'
          : _isNew
              ? 'Added'
              : 'Changed';
      final stock = await _stockMove({...entry, ...extra});
      final short = stock.plan?.errors ?? const <String>[];
      if (short.isNotEmpty) {
        // Nothing is saved: the entry and the stock must say the same.
        if (extra.isNotEmpty) await prefs.remove(_draftKey);
        if (mounted) {
          setState(() {
            _busy = false;
            _errors = [
              'Not saved: the stock cannot be changed this much. '
                  'Correct it in IMS first.',
              ...short
            ];
          });
        }
        return;
      }
      final data = <String, dynamic>{
        // A cancel changes nothing else in the saved entry.
        if (extra.isEmpty) ...entry,
        ...extra,
        if (_isNew) ...{
          'by': myName(),
          'byEmail': me?.email ?? '',
          'createdAt': FieldValue.serverTimestamp(),
        },
        'history': FieldValue.arrayUnion([
          {
            'at': DateTime.now().toIso8601String(),
            'by': myName(),
            'what': what,
            if (!_isNew && extra.isEmpty) 'total': entry['total'],
            if (_removed.isNotEmpty && extra.isEmpty) 'removed': [..._removed],
          }
        ]),
        'stockAdded': qtyList(stock.ims),
        'packAdded': qtyList(stock.pack),
      };
      // The entry and its stock go in together, or not at all.
      final write = saveChanges(stock.plan?.changes ?? [], 'Kharcha',
          also: (batch) {
        batch.set(col('purchases').doc(_id), data, SetOptions(merge: true));
        for (final m in stock.packMove.entries) {
          batch.set(
              col('packaging').doc(Uri.encodeComponent(m.key)),
              {
                if (stock.names[m.key] != null) 'name': stock.names[m.key],
                'qty': FieldValue.increment(m.value),
              },
              SetOptions(merge: true));
        }
      });
      final name = s(entry['supplier']);
      if (extra.isEmpty &&
          name.isNotEmpty &&
          !_suppliers.any((x) => x.toLowerCase() == name.toLowerCase())) {
        unawaited(col('suppliers')
            .add({'name': name, 'gstin': entry['gstin']}).then((_) {},
                onError: (Object e) => debugPrint('Supplier: $e')));
      }
      var waiting = false;
      // The draft goes only when the database has confirmed the entry.
      final done = write.then((_) => prefs.remove(_draftKey));
      await done.timeout(const Duration(seconds: 8), onTimeout: () {
        waiting = true;
        return false;
      });
      if (!mounted) return;
      showPopup(
          context,
          waiting
              ? 'No internet: kept on this device, not yet saved online.'
              : what == 'Cancelled'
                  ? 'Entry cancelled.'
                  : 'Saved.',
          wrong: waiting);
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _errors = ['Not saved: $e'];
        });
      }
    }
  }

  Future<void> _cancel() async {
    var reason = '';
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('Cancel this entry?'),
              content: TextField(
                  decoration: const InputDecoration(
                      labelText: 'Reason',
                      helperText: 'Stock it added is taken back.'),
                  onChanged: (v) => reason = v.trim()),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Go back')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, reason.isNotEmpty),
                    child: const Text('Cancel entry')),
              ],
            ));
    if (ok == true) {
      await _save(extra: {'cancelled': true, 'cancelReason': reason});
    }
  }

  Widget _text(Map<String, dynamic> into, String key, String label,
          {bool number = false, double width = 220}) =>
      SizedBox(
        width: _fit(width),
        child: TextFormField(
          initialValue: s(into[key]),
          keyboardType: number
              ? const TextInputType.numberWithOptions(
                  decimal: true, signed: true)
              : TextInputType.text,
          decoration: InputDecoration(labelText: label),
          onChanged: (v) => setState(() => into[key] = v),
        ),
      );

  /// On a phone: short boxes two in a row, long ones the whole row.
  double _fit(double wide) {
    final screen = MediaQuery.sizeOf(context).width;
    if (screen >= 600) return wide;
    return wide <= 180 ? (screen - 42) / 2 : screen - 32;
  }

  /// A box that opens a searchable list.
  Widget _choice(String label, String value, double width, VoidCallback tap) =>
      SizedBox(
        width: _fit(width),
        child: InkWell(
          onTap: tap,
          child: InputDecorator(
              decoration: InputDecoration(
                  labelText: label,
                  suffixIcon: const Icon(Icons.arrow_drop_down)),
              child: Text(value.isEmpty ? 'Choose' : value,
                  overflow: TextOverflow.ellipsis)),
        ),
      );

  /// Choose from Inventory by SKU or name, or type anything else.
  Widget _itemName(Map<String, dynamic> into) =>
      _choice('Product', s(into['name']), 260, () async {
        final got = await pickOne(context,
            title: 'Search or type a product', options: _products);
        if (got != null && mounted) setState(() => into['name'] = got);
      });

  Future<void> _pickSupplier() async {
    final got = await pickOne(context,
        title: 'Search or type a supplier', options: [
      for (final x in _suppliers) (x, s(_saved[x]?.$2['phone']))
    ]);
    if (got == null || !mounted) return;
    setState(() {
      _e['supplier'] = got;
      _fillFrom(_saved[got]?.$2);
    });
  }

  void _fillFrom(Map<String, dynamic>? supplier) {
    if (s(supplier?['gstin']).isEmpty) return;
    _e['gstin'] = supplier!['gstin'];
    _filled++;
  }

  /// Save or change the details of the supplier typed above.
  Future<void> _supplierDetails() async {
    final name = s(_e['supplier']).trim();
    final had = _saved[name];
    final got = await editSupplier(context,
        id: had?.$1,
        old: had?.$2 ?? {'name': name, 'gstin': s(_e['gstin'])},
        names: _suppliers);
    if (got == null || !mounted) return;
    final typed = got['name']!;
    // The same record when pressed again, not a second supplier.
    final stored = had == null
        ? (await col('suppliers').where('name', isEqualTo: typed).get())
            .docs
            .firstOrNull
            ?.id
        : had.$1;
    if (!mounted) return;
    setState(() {
      if (!_suppliers.contains(typed)) _suppliers = [..._suppliers, typed];
      if (stored != null) _saved[typed] = (stored, {...got});
      if (name != typed) _e['supplier'] = typed;
      _fillFrom(got);
    });
  }

  /// Redrawn after a photo fills it in.
  Widget _readBox(Widget child, String key) =>
      KeyedSubtree(key: ValueKey('$key$_filled'), child: child);

  Widget _date(Map<String, dynamic> into, String key, String label) => SizedBox(
        width: _fit(170),
        child: InkWell(
          onTap: () async {
            final got = await showDatePicker(
                context: context,
                initialDate:
                    DateTime.tryParse(s(into[key])) ?? DateTime.now(),
                firstDate: DateTime(2024),
                lastDate: DateTime(2030));
            if (got != null) setState(() => into[key] = ymd(got));
          },
          child: InputDecorator(
              decoration: InputDecoration(labelText: label),
              child: Text(s(into[key]).isEmpty ? 'Choose' : s(into[key]))),
        ),
      );

  Widget _pick(Map<String, dynamic> into, String key, String label,
          List<String> values, {double width = 220}) =>
      Drop<String>(
          width: _fit(width),
          label: label,
          value: values.contains(into[key]) ? s(into[key]) : '',
          items: {'': 'Choose', for (final v in values) v: v},
          onChanged: (v) {
            setState(() => into[key] = v);
            // The photo may have been added before GST or UPI was chosen.
            if (key == 'billType' || key == 'mode') _readNew();
          });

  Widget _part(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: children),
        ]),
      );

  Future<void> _newCategory() async {
    var name = '';
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              content: TextField(
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'New category'),
                  onChanged: (v) => name = v.trim()),
              actions: [
                FilledButton(
                    onPressed: () => Navigator.pop(c, name.isNotEmpty),
                    child: const Text('Add')),
              ],
            ));
    if (ok != true || !mounted) return;
    setState(() {
      _categories = {..._categories, name}.toList();
      _e['category'] = name;
    });
    unawaited(col('settings').doc('expenses').set({
      'categories': FieldValue.arrayUnion([name])
    }, SetOptions(merge: true)).catchError(
        (Object e) => debugPrint('Category: $e')));
  }

  Widget _billBox(bool cancelled) => FileBox(
      title: _e['billType'] == gstBill ? 'Bill' : 'Bill photo (optional)',
      saved: _bills,
      picked: _newBills,
      onChanged: () {
        setState(() {});
        _readNew();
      },
      onRemoveSaved: cancelled
          ? null
          : (f) => setState(() {
                _bills.remove(f);
                _removed.add('${f['name']}');
              }));

  Widget _actions(bool cancelled) => Wrap(spacing: 10, children: [
          if (!cancelled)
            FilledButton.icon(
                onPressed: _busy ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(_busy ? 'Saving…' : 'Save')),
          if (!cancelled && _uploadFailed)
            OutlinedButton(
                onPressed: _busy ? null : () => _save(skipFiles: true),
                child: const Text('Save without files')),
          if (!cancelled && !_isNew)
            OutlinedButton(
                onPressed: _busy ? null : _cancel,
                child: const Text('Cancel entry')),
        ]);

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    final cancelled = widget.entry?['cancelled'] == true;
    final history = widget.entry?['history'] as List? ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'New entry' : 'Entry')),
      // On a phone Save stays under the thumb.
      bottomNavigationBar: _narrow(context)
          ? SafeArea(
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: _actions(cancelled)))
          : null,
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_narrow(context)) _part('Bill photo', [_billBox(cancelled)]),
        _part('What was it', [
          _pick(_e, 'type', 'Type', expenseTypes),
          if (_e['type'] == otherType) ...[
            _pick(_e, 'category', 'Category', _categories),
            TextButton.icon(
                onPressed: _newCategory,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New category')),
          ],
          _date(_e, 'date', 'Date'),
          _choice('Supplier', s(_e['supplier']), 260, _pickSupplier),
          TextButton.icon(
              onPressed: _supplierDetails,
              icon: const Icon(Icons.badge_outlined, size: 18),
              label: const Text('Supplier details')),
          _text(_e, 'note', 'Note', width: 360),
        ]),
        if (_e['type'] != otherType)
          _part('Items', [
            for (final i in _items)
              Wrap(
                  key: ObjectKey(i),
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _itemName(i),
                    _text(i, 'qty', 'Quantity', number: true, width: 100),
                    _text(i, 'rate', 'Rate', number: true, width: 100),
                    Text(rs(n(i['qty']) * n(i['rate']))),
                    IconButton(
                        tooltip: 'Remove item',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _items.remove(i))),
                  ]),
            TextButton.icon(
                onPressed: () => setState(() => _items.add({})),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add item')),
            if (_e['type'] == stockType)
              FilterChip(
                  label: const Text('Add to IMS stock'),
                  selected: _e['stockAdd'] == true,
                  onSelected: (v) => setState(() => _e['stockAdd'] = v)),
          ]),
        _part('Bill', [
          _pick(_e, 'billType', 'Bill type', [gstBill, cashBill], width: 280),
          if (_e['billType'] == gstBill) ...[
            _readBox(_text(_e, 'gstin', 'Supplier GSTIN'), 'gstin'),
            _readBox(_text(_e, 'invoiceNo', 'Invoice number'), 'invoiceNo'),
            _date(_e, 'invoiceDate', 'Invoice date'),
            _readBox(
                _text(_e, 'taxable', 'Taxable amount', number: true, width: 160), 'taxable'),
            _readBox(
                _text(_e, 'cgst', 'CGST', number: true, width: 120), 'cgst'),
            _readBox(
                _text(_e, 'sgst', 'SGST', number: true, width: 120), 'sgst'),
            _readBox(
                _text(_e, 'igst', 'IGST', number: true, width: 120), 'igst'),
            _readBox(
                _text(_e, 'roundOff', 'Round-off', number: true, width: 120), 'roundOff'),
            FilterChip(
                label: const Text('My GSTIN is on this bill'),
                selected: _e['myGstin'] == true,
                onSelected: (v) => setState(() => _e['myGstin'] = v)),
          ],
          _readBox(
              _text(_e, 'total', 'Total amount', number: true, width: 180),
              'total'),
          if (!_narrow(context)) _billBox(cancelled),
          if (_bills.isEmpty && _newBills.isEmpty)
            _text(_e, 'noBillReason', 'No bill? Reason', width: 360),
        ]),
        _part(
            paise(entry['total']) <= 0
                ? 'Payments'
                : 'Payments (${payStatus(entry)}, balance '
                    '${rs(balanceOf(entry))})',
            [
          for (final p in _payments)
            Wrap(
                key: ObjectKey(p),
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _date(p, 'date', 'Paid on'),
                  _pick(p, 'mode', 'Mode', payModes, width: 170),
                  _text(p, 'amount', 'Amount', number: true, width: 130),
                  _text(p, 'account', 'From account', width: 160),
                  _text(p, 'person', 'Paid by', width: 150),
                  if (refModes.contains(p['mode']))
                    _readBox(
                        _text(p, 'ref', 'Reference / UTR', width: 190), 'ref'),
                  IconButton(
                      tooltip: 'Remove payment',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _payments.remove(p))),
                  FileBox(
                      title: p['mode'] == 'Cash'
                          ? 'Receipt (optional)'
                          : 'Payment screenshot',
                      saved: filesOf(p['proofs']),
                      picked: _newProofs.putIfAbsent(p, () => []),
                      onChanged: () {
                        setState(() {});
                        _readNew();
                      },
                      onRemoveSaved: cancelled
                          ? null
                          : (f) => setState(() {
                                p['proofs'] = filesOf(p['proofs'])
                                  ..removeWhere((x) => x['path'] == f['path']);
                                _removed.add('${f['name']}');
                              })),
                ]),
          TextButton.icon(
              onPressed: () => setState(() => _payments.add({
                    'date': today(),
                    'mode': 'Cash',
                    'amount': balanceOf(entry) > 0 ? balanceOf(entry) : '',
                    'person': myName(),
                  })),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add payment')),
          if (balanceOf(entry) > 0) _date(_e, 'dueDate', 'Due date'),
        ]),
        if (_reading > 0)
          const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Row(children: [
                SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10),
                Expanded(child: Text('Reading the photo…')),
              ]))
        else if (_readNote.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_readNote,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
        if (_errors.isNotEmpty) ErrorBox(_errors),
        if (history.isNotEmpty)
          _part('History', [
            for (final h in history)
              Text('${s((h as Map)['at']).replaceFirst('T', ' ').split('.').first}'
                  '  ${h['what']} by ${h['by']}'
                  '${h['removed'] == null ? '' : ' (removed file ${(h['removed'] as List).join(', ')})'}'),
          ]),
        if (!_narrow(context)) _actions(cancelled),
      ]),
    );
  }
}
