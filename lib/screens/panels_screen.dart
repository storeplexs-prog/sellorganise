import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:intl/intl.dart';

import '../data.dart';
import '../panels.dart';
import '../ui.dart';
import '../widgets.dart';

/// All seller panels, account-wise: log in inside the app, press Done,
/// and the app reads orders, returns, payments and sales by itself.
class PanelsScreen extends StatelessWidget {
  const PanelsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AccountsBuilder(builder: (context, accounts) {
      return QueryList(
        query: col('panelSync'),
        builder: (context, docs) {
          final byAcc = {for (final d in docs) s(d.data()['account']): d.data()};
          return LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 900;
            final cols = box.maxWidth >= 1300 ? 3 : (box.maxWidth >= 700 ? 2 : 1);
            final pad = wide ? 28.0 : 14.0;
            final w = (box.maxWidth - pad * 2 - (cols - 1) * 16) / cols;
            return ListView(
              padding: EdgeInsets.fromLTRB(pad, 8, pad, 40),
              children: [
                if (kIsWeb)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 14),
                    child: AppCard(
                      title: 'Open panels from the phone or PC app',
                      child: Text(
                          'Logging in to seller panels works inside the SellOrganise phone and PC apps. Results show here too.',
                          style: TextStyle(color: AppColors.muted)),
                    ),
                  ),
                Wrap(spacing: 16, runSpacing: 16, children: [
                  for (final a in accounts)
                    SizedBox(
                        width: w,
                        child: _PanelCard(account: a, sync: byAcc[a])),
                ]),
              ],
            );
          });
        },
      );
    });
  }
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({required this.account, required this.sync});
  final String account;
  final Map<String, dynamic>? sync;

  @override
  Widget build(BuildContext context) {
    final info = panelFor(account);
    final c = channelColor(account);
    final r = sync;
    final ts = r?['syncedAt'];
    final when = ts is Timestamp
        ? DateFormat('d MMM, h:mm a').format(ts.toDate())
        : null;

    Widget fig(String label, String value, {Color? color}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value,
                  style: TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15, color: color)),
            ),
          ]),
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: c, borderRadius: BorderRadius.circular(11)),
                child: Text(channelShort(account),
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(account,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                        when == null
                            ? (info.canAnalyse
                                ? 'Not analysed yet'
                                : 'Login only · auto-analysis coming next')
                            : 'Last analysed $when',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ),
            ]),
            if (r != null) ...[
              const SizedBox(height: 14),
              Row(children: [
                fig('Pending', '${n(r['pending']).toInt()}',
                    color: n(r['pending']) > 0 ? AppColors.amber : null),
                fig('Ready', '${n(r['readyToShip']).toInt()}'),
                fig('Shipped', '${n(r['shipped']).toInt()}'),
                fig('Cancelled', '${n(r['cancelled']).toInt()}'),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                fig('Returns', '${n(r['customerReturns']).toInt()}',
                    color: AppColors.red),
                fig('RTO', '${n(r['rto']).toInt()}', color: AppColors.red),
                fig('Return fees', rs(n(r['returnFees']))),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                fig('Ready to transfer', rs(n(r['upcomingNet'])),
                    color: n(r['upcomingNet']) >= 0
                        ? AppColors.green
                        : AppColors.red),
                fig('Received (30 days)', rs(n(r['paid30']))),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                fig('Orders (${s(r['period']).isEmpty ? 'dashboard' : s(r['period'])})',
                    '${n(r['dashOrders']).toInt()}'),
                fig('Sales', rs(n(r['dashSales']))),
              ]),
            ],
            const SizedBox(height: 14),
            if (!kIsWeb)
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => PanelBrowser(
                                account: account, analyse: false))),
                    icon: const Icon(Icons.login, size: 18),
                    label: const Text('Log in'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: info.canAnalyse
                        ? () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    PanelBrowser(account: account, analyse: true)))
                        : null,
                    icon: const Icon(Icons.auto_awesome, size: 18),
                    label: const Text('Done – analyse'),
                  ),
                ),
              ]),
          ],
        ),
      ),
    );
  }
}

/// Built-in browser for one seller panel. The person logs in here;
/// "Done – analyse" walks the panel and saves the numbers.
class PanelBrowser extends StatefulWidget {
  const PanelBrowser({super.key, required this.account, required this.analyse});
  final String account;
  final bool analyse;

  @override
  State<PanelBrowser> createState() => _PanelBrowserState();
}

class _PanelBrowserState extends State<PanelBrowser> {
  InAppWebViewController? _web;
  Completer<void>? _loaded;
  String _title = '';
  bool _busy = false;
  String _step = '';
  double _progress = 0;

  PanelInfo get _info => panelFor(widget.account);

  Future<void> _open(String url) async {
    _loaded = Completer<void>();
    await _web?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
    await _loaded!.future.timeout(const Duration(seconds: 40), onTimeout: () {});
  }

  Future<Map<String, dynamic>> _run(SyncStep step) async {
    final res = await _web?.callAsyncJavaScript(functionBody: jsFor(step));
    final v = res?.value;
    if (v is Map) return Map<String, dynamic>.from(v);
    if (v is String) {
      try {
        final d = jsonDecode(v);
        if (d is Map) return Map<String, dynamic>.from(d);
      } catch (_) {}
    }
    return {};
  }

  Future<void> _analyse() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _progress = 0;
    });
    final out = <String, dynamic>{};
    try {
      final base = Uri.parse(_info.home);
      final origin = '${base.scheme}://${base.host}';
      final steps = meeshoSteps;
      String sid = '';
      for (var i = 0; i < steps.length; i++) {
        final st = steps[i];
        setState(() {
          _step = st.label;
          _progress = i / steps.length;
        });
        await _open(origin + st.path.replaceAll('{sid}', sid));
        final r = await _run(st);
        if (i == 0) {
          if (r['login'] == false || s(r['sid']).isEmpty) {
            if (mounted) {
              toast(context, 'Please log in to the panel first, then press Done.');
            }
            return;
          }
          sid = s(r['sid']);
        }
        out.addAll(r);
      }
      await saveSync(widget.account, out);
      if (mounted) {
        toast(context, '${widget.account}: analysis saved.');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not finish: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.account, style: const TextStyle(fontSize: 16)),
          Text(_title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ]),
        actions: [
          IconButton(
              tooltip: 'Back',
              onPressed: () => _web?.goBack(),
              icon: const Icon(Icons.arrow_back_ios_new, size: 18)),
          IconButton(
              tooltip: 'Reload',
              onPressed: () => _web?.reload(),
              icon: const Icon(Icons.refresh)),
          IconButton(
              tooltip: 'Panel home',
              onPressed: () => _open(_info.home),
              icon: const Icon(Icons.home_outlined)),
        ],
      ),
      floatingActionButton: _info.canAnalyse && !_busy
          ? FloatingActionButton.extended(
              onPressed: _analyse,
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Done – analyse'),
            )
          : null,
      body: Stack(children: [
        InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(_info.home)),
          initialSettings: InAppWebViewSettings(
            userAgent: desktopUserAgent,
            preferredContentMode: UserPreferredContentMode.DESKTOP,
            javaScriptEnabled: true,
            domStorageEnabled: true,
            thirdPartyCookiesEnabled: true,
            useWideViewPort: true,
            loadWithOverviewMode: true,
            supportZoom: true,
            builtInZoomControls: true,
            displayZoomControls: false,
          ),
          onWebViewCreated: (c) {
            _web = c;
            if (widget.analyse) {
              Future.delayed(const Duration(seconds: 2), _analyse);
            }
          },
          onTitleChanged: (c, t) => setState(() => _title = t ?? ''),
          onLoadStop: (c, url) {
            final l = _loaded;
            if (l != null && !l.isCompleted) l.complete();
          },
        ),
        if (_busy)
          Positioned.fill(
            child: Container(
              color: Colors.black.withValues(alpha: 0.55),
              alignment: Alignment.center,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: SizedBox(
                    width: 300,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.auto_awesome,
                          color: AppColors.primary, size: 32),
                      const SizedBox(height: 10),
                      const Text('Analysing panel…',
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 17)),
                      const SizedBox(height: 6),
                      Text(_step,
                          style: const TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 14),
                      LinearProgressIndicator(value: _progress),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
