// FACULTY EXPLANATION:
// "For shared trips the server owns the balances. This screen collects actions and reloads
// the result."
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/store.dart';
import '../personal/details.dart';
import 'shared_trip_store.dart';

// Create a random request ID so a retry of the same draft can be recognized by the server.
String financeRequestId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20)
  ].join('-');
}

// This dashboard receives a shared trip, signed-in user ID and Supabase store.
class SharedFinance extends StatefulWidget {
  const SharedFinance(
      {super.key, required this.store, required this.trip, required this.uid});
  final SharedTripStore store;
  final CloudRow trip;
  final String uid;
  // Create the State that observes financial activity for this trip.
  @override
  State<SharedFinance> createState() => _SharedFinanceState();
}

// Keep the active snapshot, subscription and request status together.
class _SharedFinanceState extends State<SharedFinance> {
  // Identify the trip for every financial request.
  String get trip => widget.trip['id'];
  // Compare the current account with the treasurer to choose which controls to show.
  bool get treasurer => widget.uid == widget.trip['treasurer_id'];
  // Map account IDs to names for the balances and transfer history.
  Map<String, String> get names => {
        for (final m in widget.trip['members'])
          m['user_id'] as String: m['profile']['display_name'] as String
      };
  late final StreamSubscription<void> subscription;
  late Future<CloudRow> snapshot;
  bool busy = false;
  String? error;
  // Request the current financial snapshot from the store.
  Future<CloudRow> load() => widget.store.financeSnapshot(trip);
  // Replace the displayed query so Flutter waits for fresh balances.
  void refresh() {
    if (mounted) setState(() => snapshot = load());
  }

  // Load once and listen for activity. Each notification requests new data from
  // PostgreSQL.
  @override
  void initState() {
    super.initState();
    snapshot = load();
    subscription = widget.store.financeChanges(trip, widget.uid).listen((_) {
      if (!mounted) return;
      setState(() {
        error = null;
        snapshot = load();
      });
    }, onError: (Object _) {
      if (!mounted) return;
      setState(
          () => error = 'Live updates interrupted. Refresh to check balances.');
    });
  }

  // Stop listening when this dashboard leaves the widget tree.
  @override
  void dispose() {
    subscription.cancel();
    super.dispose();
  }

  // Guard against repeated taps, wait for the action and refresh after success.
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      refresh();
    } catch (_) {
      if (mounted) {
        setState(() => error =
            'Could not finish. Refresh to check the record and your connection.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // Add the current trip ID to each remote function call.
  Future<dynamic> rpc(String name, CloudRow values) =>
      widget.store.financeAction(name, {'p_trip': trip, ...values});
  // Disable the action button while another operation is running.
  Widget action(String label, Future<void> Function() fn) =>
      TextButton(onPressed: busy ? null : () => run(fn), child: Text(label));
  // Download an attached receipt or pick and upload an image for this expense.
  Future<void> receipt(CloudRow e) async {
    final path = '$trip/${e['id']}';
    if (e['receipt'] == true) {
      final bytes = await widget.store.receiptBytes(path);
      if (mounted) {
        await showDialog<void>(
            context: context,
            builder: (_) => AlertDialog(
                title: const Text('Receipt'), content: Image.memory(bytes)));
      }
    } else {
      final bytes = await pickReceipt();
      if (bytes == null) return;
      await widget.store.attachReceipt(path, bytes, receiptType(bytes));
    }
  }

  // Open the correct input dialog and route its values to the expense, contribution or
  // payment RPC.
  Future<void> entry(String kind,
      {String? recipient, bool pool = false, BigInt? maximum}) async {
    await showDialog<void>(
        context: context,
        builder: (_) => _FinanceEntry(
            kind: kind,
            names: names,
            uid: widget.uid,
            maximum: maximum,
            save: (values) async {
              if (kind == 'Expense') {
                await rpc('submit_shared_expense', values);
              } else if (kind == 'Contribution') {
                await rpc('record_shared_contribution', values);
              } else {
                await rpc('request_shared_payment',
                    {...values, 'p_recipient': recipient, 'p_pool': pool});
              }
            }));
  }

  // Display the snapshot with approval controls, balances, transfers and activity history.
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Shared finances', style: Theme.of(context).textTheme.titleLarge),
        TextButton(onPressed: refresh, child: const Text('Refresh finances')),
        if (error != null) Text(error!),
        FutureBuilder<CloudRow>(
            future: snapshot,
            builder: (_, s) {
              if (s.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (s.hasError) {
                return const Text(
                    'Finances unavailable. Check your connection and refresh.');
              }
              final data = s.requireData;
              final balances = <String?, BigInt>{
                for (final b in data['balances'])
                  b['member_id'] as String?: BigInt.parse(b['net_paise'])
              };
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if ((data['activity'] as List).isEmpty)
                      const Text('No shared financial activity yet.'),
                    action('Submit expense', () => entry('Expense')),
                    if (treasurer)
                      action(
                          'Record contribution', () => entry('Contribution')),
                    for (final status in ['pending', 'approved', 'rejected'])
                      ExpansionTile(
                          title: Text(
                              '${status[0].toUpperCase()}${status.substring(1)} expenses'),
                          children: [
                            for (final e in data['expenses'])
                              if (e['status'] == status)
                                ListTile(
                                    title: Text(
                                        '${e['title']} · ${rupees(e['amount_paise'])}'),
                                    subtitle: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                              '${e['expense_date']} · ${e['category']} · ${e['funding_source']} · ${names[e['payer_id']]}'),
                                          if (e['notes'] != '')
                                            Text(e['notes']),
                                          for (final split
                                              in (e['splits'] as Map).entries)
                                            Text(
                                                '${names[split.key]} · ${rupees(split.value)}'),
                                          if (e['review_reason']?.isNotEmpty ==
                                              true)
                                            Text(e['review_reason']),
                                          if (e['receipt'] == true ||
                                              (status == 'pending' &&
                                                  e['submitted_by'] ==
                                                      widget.uid))
                                            action(
                                                e['receipt'] == true
                                                    ? 'View receipt'
                                                    : 'Attach receipt',
                                                () => receipt(e)),
                                          if (status == 'pending' && treasurer)
                                            Wrap(children: [
                                              for (final approve in [
                                                true,
                                                false
                                              ])
                                                action(
                                                    approve
                                                        ? 'Approve'
                                                        : 'Reject', () async {
                                                  final reason = approve
                                                      ? ''
                                                      : await showDialog<
                                                              String>(
                                                          context: context,
                                                          builder: (_) =>
                                                              const _Reason());
                                                  if (reason != null) {
                                                    await rpc(
                                                        'review_shared_expense',
                                                        {
                                                          'p_expense': e['id'],
                                                          'p_approve': approve,
                                                          'p_reason': reason
                                                        });
                                                  }
                                                })
                                            ])
                                        ]))
                          ]),
                    ExpansionTile(
                        title: const Text('Contributions'),
                        children: [
                          for (final c in data['contributions'])
                            ListTile(
                                title: Text(
                                    '${names[c['member_id']]} · ${rupees(c['amount_paise'])}'),
                                subtitle: Text('${c['paid_on']} ${c['notes']}'))
                        ]),
                    ExpansionTile(
                        title: const Text('Balances and suggested payments'),
                        children: [
                          for (final b in balances.entries)
                            ListTile(
                                title: Text(names[b.key] ?? 'Available pool'),
                                trailing: Text(bigRupees(
                                    b.key == null ? -b.value : b.value))),
                          if (treasurer &&
                              (balances[null] ?? BigInt.zero).isNegative &&
                              (balances[widget.uid] ?? BigInt.zero) >
                                  BigInt.zero)
                            action(
                                'Request my pool refund',
                                () => entry('Payment',
                                    recipient: widget.uid,
                                    pool: true,
                                    maximum:
                                        balances[widget.uid]! < -balances[null]!
                                            ? balances[widget.uid]!
                                            : -balances[null]!)),
                          for (final p in suggestions(balances))
                            ListTile(
                                title: Text(
                                    '${names[p.from] ?? 'Pool'} → ${names[p.to]} · ${bigRupees(p.amount)}'),
                                trailing: (p.from == widget.uid ||
                                        (p.from == null && treasurer))
                                    ? action(
                                        'Record',
                                        () => entry('Payment',
                                            recipient: p.to,
                                            pool: p.from == null,
                                            maximum: p.amount))
                                    : null)
                        ]),
                    ExpansionTile(
                        title: const Text('Payments and refunds'),
                        children: [
                          for (final p in data['payments'])
                            ListTile(
                                title: Text(
                                    '${names[p['payer_id']] ?? 'Pool'} → ${names[p['recipient_id']]} · ${rupees(p['amount_paise'])}'),
                                subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(p['status']),
                                      Text(
                                          'Requested by ${names[p['requested_by']]} ? ${DateTime.parse(p['created_at']).toLocal()}'),
                                      if (p['decided_by'] != null)
                                        Text(
                                            'Reviewed by ${names[p['decided_by']]} ? ${DateTime.parse(p['decided_at']).toLocal()}'),
                                      if (p['status'] == 'pending' &&
                                          p['requested_by'] ==
                                              p['recipient_id'])
                                        const Text(
                                            'Another trip member must confirm this refund.'),
                                      if (p['status'] == 'pending' &&
                                          widget.uid != p['requested_by'] &&
                                          (p['recipient_id'] ==
                                                  p['requested_by'] ||
                                              p['recipient_id'] == widget.uid))
                                        Wrap(children: [
                                          for (final confirm in [true, false])
                                            action(
                                                confirm
                                                    ? 'Confirm receipt'
                                                    : 'Reject payment',
                                                () async {
                                              await rpc(
                                                  'decide_shared_payment', {
                                                'p_payment': p['id'],
                                                'p_confirm': confirm
                                              });
                                            })
                                        ])
                                    ]))
                        ]),
                    ExpansionTile(
                        title: const Text('Financial activity'),
                        children: [
                          for (final a in data['activity'])
                            ListTile(
                                title: Text(a['event']),
                                subtitle: Text(
                                    '${names[a['actor_id']]} · ${DateTime.parse(a['created_at']).toLocal()}'))
                        ])
                  ]);
            })
      ]);
}

// Check the image signature before labelling a receipt as PNG or JPEG.
String receiptType(Uint8List b) {
  if (b.length >= 8 && b.take(8).join(',') == '137,80,78,71,13,10,26,10') {
    return 'image/png';
  }
  if (b.length >= 3 && b[0] == 255 && b[1] == 216 && b[2] == 255) {
    return 'image/jpeg';
  }
  throw const FormatException('Choose a JPEG or PNG receipt.');
}

// Format large signed paise balances without converting through floating-point rupees.
String bigRupees(BigInt value) {
  final digits = value.abs().toString().padLeft(3, '0');
  return '${value.isNegative ? '-' : ''}₹${digits.substring(0, digits.length - 2)}.${digits.substring(digits.length - 2)}';
}

typedef Recommendation = ({String? from, String to, BigInt amount});
// Pair amounts owed with amounts due. A null source represents the pool. Suggestions do
// not move money.
List<Recommendation> suggestions(Map<String?, BigInt> balances) {
  final remaining = Map.of(balances);
  final ids = remaining.keys.toList()
    ..sort((a, b) => (a ?? '').compareTo(b ?? ''));
  final result = <Recommendation>[];
  for (final from in ids) {
    for (final to in ids.whereType<String>()) {
      final debt = -remaining[from]!, claim = remaining[to]!;
      if (debt <= BigInt.zero || claim <= BigInt.zero) continue;
      final amount = debt < claim ? debt : claim;
      result.add((from: from, to: to, amount: amount));
      remaining[from] = amount - debt;
      remaining[to] = claim - amount;
    }
  }
  return result;
}

// Ask the treasurer for an optional rejection explanation.
class _Reason extends StatelessWidget {
  const _Reason();
  // Return the entered reason when the treasurer confirms the rejection.
  @override
  Widget build(BuildContext context) {
    var reason = '';
    return AlertDialog(
        title: const Text('Reject expense'),
        content: TextField(
            maxLength: 2000,
            decoration: const InputDecoration(labelText: 'Reason (optional)'),
            onChanged: (v) => reason = v),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, reason),
              child: const Text('Reject'))
        ]);
  }
}

// Reuse one dialog for expense, contribution and transfer requests.
class _FinanceEntry extends StatefulWidget {
  const _FinanceEntry(
      {required this.kind,
      required this.names,
      required this.uid,
      required this.save,
      this.maximum});
  final String kind, uid;
  final Map<String, String> names;
  final BigInt? maximum;
  final Future<void> Function(CloudRow) save;
  // Create a draft that retains the same request ID across retries.
  @override
  State<_FinanceEntry> createState() => _FinanceEntryState();
}

// Track the draft fields, individual allocations and validation feedback.
class _FinanceEntryState extends State<_FinanceEntry> {
  final request = financeRequestId();
  late String member = widget.uid;
  String title = '',
      category = '',
      notes = '',
      source = 'personal',
      amount = '';
  DateTime day = DateTime.now();
  final allocations = <String, String>{};
  bool saving = false;
  String? error;
  // Check whether the form needs expense-specific fields such as payer and shares.
  bool get expense => widget.kind == 'Expense';
  // Convert money to paise, check payment limits and require exact split totals before
  // sending the draft.
  Future<void> save() async {
    final total = parsePaise(amount);
    if (total == null ||
        total <= 0 ||
        (widget.maximum != null && BigInt.from(total) > widget.maximum!)) {
      setState(() =>
          error = 'Enter a positive amount within the outstanding balance.');
      return;
    }
    final values = <String, dynamic>{'p_request': request, 'p_amount': total};
    if (widget.kind != 'Payment') {
      values.addAll(
          {'p_day': day.toIso8601String().split('T').first, 'p_notes': notes});
    }
    if (expense) {
      final splits = <String, int>{};
      for (final a
          in allocations.entries.where((e) => e.value.trim().isNotEmpty)) {
        final value = parsePaise(a.value);
        if (value == null) {
          setState(() => error = 'Check the participant amounts.');
          return;
        }
        splits[a.key] = value;
      }
      if (title.trim().isEmpty ||
          category.trim().isEmpty ||
          splits.values.fold(BigInt.zero, (sum, v) => sum + BigInt.from(v)) !=
              BigInt.from(total)) {
        setState(() => error =
            'Enter a title and category. Shares must add up to the total.');
        return;
      }
      values.addAll({
        'p_title': title,
        'p_category': category,
        'p_payer': member,
        'p_source': source,
        'p_splits': splits
      });
    } else if (widget.kind == 'Contribution') {
      values['p_member'] = member;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save(values);
      if (mounted) Navigator.pop(context);
    } catch (e, stackTrace) {
      debugPrint('Shared finance save failed: $e');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        setState(() => error = 'Unable to save: $e');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  // Choose the keyboard and input limits for a labelled field.
  Widget field(String label, ValueChanged<String> changed,
          {bool money = false, int? limit}) =>
      TextField(
          onChanged: changed,
          maxLength: limit,
          keyboardType: money
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(labelText: label));
  // Show the fields relevant to this kind of request and disable repeated saves.
  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(widget.kind),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (expense) field('Title', (v) => title = v, limit: 120),
            field('Amount (₹)', (v) => amount = v, money: true),
            if (widget.kind != 'Payment') ...[
              DropdownButtonFormField<String>(
                  value: member,
                  decoration: InputDecoration(
                      labelText: expense ? 'Paying member' : 'Contributor'),
                  items: [
                    for (final m in widget.names.entries)
                      DropdownMenuItem(value: m.key, child: Text(m.value))
                  ],
                  onChanged: (v) => setState(() => member = v!)),
              TextButton(
                  child: Text(day.toIso8601String().split('T').first),
                  onPressed: () async {
                    final picked = await showDatePicker(
                        context: context,
                        initialDate: day,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100));
                    if (picked != null && mounted) setState(() => day = picked);
                  }),
              field('Notes', (v) => notes = v, limit: 2000)
            ],
            if (expense) ...[
              field('Category', (v) => category = v, limit: 80),
              DropdownButton<String>(
                  value: source,
                  items: const [
                    DropdownMenuItem(
                        value: 'personal', child: Text('Personal funds')),
                    DropdownMenuItem(value: 'pool', child: Text('Trip pool'))
                  ],
                  onChanged: (v) => setState(() => source = v!)),
              for (final m in widget.names.entries)
                field('${m.value} share (₹)', (v) => allocations[m.key] = v,
                    money: true)
            ],
            if (error != null) Text(error!)
          ])),
          actions: [
            TextButton(
                onPressed: saving ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: saving ? null : save, child: const Text('Save'))
          ]);
}
