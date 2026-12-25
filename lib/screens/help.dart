import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';

/// Ready answers about the app: (words to look for, answer, page to open).
const _answers = <(String, String, String)>[
  ('label|print|crop|sort',
      'Open Labels and add the label PDF. The app sorts it by SKU and courier.',
      'Labels'),
  ('stock|inventory|sync',
      'Add stock once on the master SKU in Update Inventory. Linked channel SKUs use the same stock.',
      'Update Inventory'),
  ('link|sku|listing',
      'Open Link Channel SKUs and join each listing to one master SKU.',
      'Link Channel SKUs'),
  ('bundle|combo|pack of',
      'Make a bundle from your master SKUs. Its stock is worked out from them.',
      'Bundles'),
  ('return|rto', 'Open Channel Returns to receive a returned parcel, then Putaway.',
      'Channel Returns'),
  ('order|pack|ship|scan',
      'Shipments shows what to pack. Scan the label in Scan & Pack to check each parcel.',
      'Shipments'),
  ('channel|amazon|flipkart|meesho|account|api',
      'Open Channels to add a seller account and see whether it is working.',
      'Channels'),
  ('password|login|otp|code',
      'On the login screen press "Forgot password?". A reset link comes by email.',
      ''),
];

/// The floating Help button over the PC app.
class HelpButton extends StatelessWidget {
  const HelpButton({super.key, required this.child, required this.onOpen});
  final Widget child;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned.fill(child: child),
        // The label sorter is a web view, so the button stays clear of the
        // middle of the page.
        Positioned(
          right: 18,
          // Above the page's own button (Add account and the like).
          bottom: 88,
          child: FloatingActionButton.extended(
            heroTag: 'help',
            backgroundColor: AppColors.side,
            onPressed: () => openHelp(context, onOpen),
            icon: const Icon(Icons.chat_bubble_outline),
            label: const Text('Help'),
          ),
        ),
      ]);
}

Future<void> openHelp(BuildContext context, ValueChanged<String>? onOpen) =>
    showDialog<void>(context: context, builder: (_) => _HelpDialog(onOpen));

class _HelpDialog extends StatefulWidget {
  const _HelpDialog(this.onOpen);
  final ValueChanged<String>? onOpen;

  @override
  State<_HelpDialog> createState() => _HelpDialogState();
}

class _Line {
  _Line(this.text, {this.mine = false, this.page = '', this.ticket});
  final String text;
  final bool mine;
  final String page;

  /// The question to send to the team, when a callback is offered.
  final String? ticket;
}

class _HelpDialogState extends State<_HelpDialog> {
  final _ask = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  final _lines = <_Line>[
    _Line('Hi, I am the SellOrganise help assistant. What do you need help with?')
  ];

  @override
  void dispose() {
    _ask.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _add(List<_Line> more) {
    setState(() => _lines.addAll(more));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  void _send(String text) {
    final q = text.trim();
    if (q.isEmpty) return;
    _ask.clear();
    final low = q.toLowerCase();
    final person = RegExp('person|human|call|ticket|complain').hasMatch(low);
    final hit =
        person
        ? null
        : _answers
            .where((a) => RegExp(a.$1).hasMatch(low))
            .cast<(String, String, String)?>()
            .firstWhere((_) => true, orElse: () => null);
    _add([
      _Line(q, mine: true),
      hit != null
          ? _Line(hit.$2, page: hit.$3)
          : _Line(
              person
                  ? 'I can raise a ticket so the team calls you back.'
                  : 'I am not sure about that. Shall I send it to the team?',
              ticket: q),
    ]);
  }

  Future<void> _raise(String question) async {
    if (_sending) return;
    setState(() => _sending = true);
    final who = FirebaseAuth.instance.currentUser?.email ?? '';
    try {
      // The ticket is a task, so it shows up in the team's task list.
      await col('tasks').add({
        'title': 'Callback: $question',
        'account': allAccounts,
        'daily': false,
        'date': today(),
        'priority': 'High',
        'status': 'To do',
        'notes': 'Asked in Help by $who',
        'doneDates': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (mounted) _add([_Line('Ticket saved in Tasks for the team.')]);
    } catch (e) {
      if (mounted) _add([_Line('Ticket not saved: $e')]);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _bubble(_Line l) => Align(
        alignment: l.mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          constraints: const BoxConstraints(maxWidth: 300),
          decoration: BoxDecoration(
              color: l.mine ? AppColors.primary : AppColors.mint,
              borderRadius: BorderRadius.circular(14)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.text,
                style:
                    TextStyle(color: l.mine ? Colors.white : AppColors.text)),
            if (l.page.isNotEmpty && widget.onOpen != null)
              TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onOpen!(l.page);
                  },
                  child: Text('Open ${l.page}')),
            if (l.ticket != null)
              TextButton(
                  onPressed: _sending ? null : () => _raise(l.ticket!),
                  child: const Text('Request a callback')),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Row(children: [
          LogoMark(size: 30),
          SizedBox(width: 10),
          Text('Help'),
        ]),
        content: SizedBox(
          width: 380,
          height: 420,
          child: Column(children: [
            Expanded(
              child: ListView(
                  controller: _scroll,
                  children: [for (final l in _lines) _bubble(l)]),
            ),
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final q in [
                  'Sort my labels',
                  'Update stock',
                  'Link a SKU',
                  'Talk to a person'
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(label: Text(q), onPressed: () => _send(q)),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _ask,
              onSubmitted: _send,
              decoration: InputDecoration(
                  hintText: 'Type your question',
                  suffixIcon: IconButton(
                      tooltip: 'Send',
                      onPressed: () => _send(_ask.text),
                      icon: const Icon(Icons.send))),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      );
}
