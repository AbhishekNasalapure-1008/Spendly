// FACULTY EXPLANATION:
// "I use the current trip ID to connect member actions, costs and reviews to the same
// local ledger."
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/schema.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import '../personal/details.dart';
import '../personal/layout.dart';
import '../personal/ledger.dart';
import '../planning/forms.dart';
import 'groups.dart';
import 'settlement_screen.dart';
import 'settlement_book.dart';
import 'trip_book.dart';

// The route identifies both the trip and the section to display.
class TripScreen extends ConsumerStatefulWidget {
  const TripScreen(this.id, {super.key, this.section = 'overview'});
  final int id;
  final String section;
  // Create the State that holds the activity and approval filters.
  @override
  ConsumerState<TripScreen> createState() => _TripScreenState();
}

// Coordinate the trip forms and refresh the screen after writes.
class _TripScreenState extends ConsumerState<TripScreen> {
  String filter = 'All', reviewFilter = 'Pending';
  // Read the trip ID supplied by the route.
  int get id => widget.id;
  // Push a section of this trip onto the navigation stack.
  void open(String section) => context.push('/groups/$id/$section');
  // Run the supplied TripBook action and notify the trip providers when it succeeds.
  Future<void> write(Future<void> Function(TripBook) action) async {
    final db = await ref.read(databaseProvider.future);
    await action(TripBook(db));
    if (mounted) ref.read(tripRevision.notifier).state++;
  }

  // Ask the user before running a consequential trip action.
  Future<void> confirm(String title, String detail,
      Future<void> Function(TripBook) action) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (d) =>
            AlertDialog(title: Text(title), content: Text(detail), actions: [
              TextButton(
                  onPressed: () => Navigator.pop(d),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(d, true),
                  child: const Text('Confirm'))
            ]));
    if (yes != true || !mounted) return;
    try {
      await write(action);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is FormatException
                ? e.message
                : 'Could not save change. Please retry.')));
      }
    }
  }

  // Present the supplied fields and save action in the shared planning dialog.
  Future<void> form(String title, List<Widget> fields,
          Future<void> Function(TripBook) save) =>
      showDialog<void>(
          context: context,
          builder: (_) => PlanningForm(
              title: title, fields: fields, save: () => write(save)));
  // Build a selector that reports the chosen member ID to its caller.
  Widget memberField(String label, List<RowData> members, int initial,
          ValueChanged<int> change) =>
      DropdownButtonFormField<int>(
          value: initial,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final m in members)
              DropdownMenuItem(
                  value: m['id'] as int, child: Text(m['name'] as String))
          ],
          onChanged: (v) {
            if (v != null) change(v);
          });
  // Collect the contributor, amount, date and notes for a new or edited deposit.
  void contribution(TripData d, [RowData? old]) {
    final members = d.members
        .where((r) => r['active'] == 1 || r['id'] == old?['member'])
        .toList();
    var member = old?['member'] as int? ?? d.trip['actor'] as int;
    if (!members.any((r) => r['id'] == member)) member = d.trip['actor'] as int;
    var amount = old?['amount'] as int? ?? 0,
        day = old?['day'] as int? ?? dayKey(DateTime.now()),
        notes = old?['notes'] as String? ?? '';
    form(
        old == null ? 'Record contribution' : 'Edit contribution',
        [
          memberField('Participant', members, member, (v) => member = v),
          moneyField(old?['amount'] as int?, (v) => amount = v),
          dayField('Contribution date', day, (v) => day = v),
          tripText('Notes', notes, (v) => notes = v)
        ],
        (b) => b.contribute(id, member, amount, day, notes,
            id: old?['id'] as int?));
  }

  // Show the roster and controls for local roles and membership.
  List<Widget> members(TripData d, bool active) => [
        InfoCard('${rupees(d.trip['collected'] as int)} collected',
            '${d.trip['people']} active members',
            dark: true),
        for (final m in d.members)
          Card(
              child: ExpansionTile(
                  title: Text("${m['name']} · ${rupees(m['total'] as int)}"),
                  subtitle: Text(m['active'] == 0
                      ? 'Removed'
                      : m['id'] == d.trip['treasurer']
                          ? 'Treasurer'
                          : 'Member'),
                  children: [
                if (active && m['active'] == 1)
                  Wrap(children: [
                    if (m['id'] != d.trip['treasurer'])
                      TextButton(
                          onPressed: () => confirm(
                              'Assign treasurer?',
                              "Give ${m['name']} local review responsibility?",
                              (b) => b.memberAction(
                                  id, m['id'] as int, 'Set treasurer')),
                          child: const Text('Assign treasurer')),
                    TextButton(
                        onPressed: () => confirm(
                            'Remove member?',
                            "${m['name']} will leave the active roster. Financial history is retained.",
                            (b) =>
                                b.memberAction(id, m['id'] as int, 'Remove')),
                        child: const Text('Remove member'))
                  ])
              ])),
        if (active)
          OutlinedButton(
              onPressed: () {
                var name = '';
                form(
                    'Add member',
                    [
                      tripText('Member name', '', (s) => name = s,
                          required: true)
                    ],
                    (b) => b.member(id, name));
              },
              child: const Text('Add member')),
        const SizedBox(height: 12),
        const Text('Contribution ledger'),
        for (final c in d.contributions)
          ListTile(
              title: Text("${c['name']} · ${rupees(c['amount'] as int)}"),
              subtitle: Text(
                  "${displayDay(context, c['day'] as int)} · ${c['notes']}"),
              trailing: active
                  ? IconButton(
                      tooltip: 'Edit contribution',
                      icon: const Icon(Icons.edit),
                      onPressed: () => contribution(d, c))
                  : null),
        if (active)
          FilledButton(
              onPressed: () => contribution(d),
              child: const Text('Record contribution'))
      ];
  // Collect replacement allocations and let SettlementBook check whether correction is
  // allowed.
  Future<void> correctSplit(RowData expense, TripData data) async {
    final ids = parseParticipants(expense['participants'] as String);
    String type = 'Equal', values = '';
    await form(
        'Correct split',
        [
          Text(
              "Choose a replacement allocation for ${expense['title']}. The previous allocation stays in trip activity."),
          SplitPicker(
              participants: [
                for (final id in ids)
                  (
                    id: id,
                    name: data.members.singleWhere((m) => m['id'] == id)['name']
                        as String
                  )
              ],
              totalAmount: expense['amount'] as int,
              onChanged: (t, v) {
                type = t;
                values = v;
              })
        ],
        (book) => SettlementBook(book.db)
            .updateSplit(id, expense['id'] as int, type, values));
  }

  // Display one expense with its receipt and any available review actions.
  Widget expense(RowData e, TripData d, {bool review = false}) => Card(
      color: Colors.white,
      child: ExpansionTile(
          title: Text("${e['title']} · ${rupees(e['amount'] as int)}"),
          subtitle: Text("${e['name']} · ${e['status']}"),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          childrenPadding: const EdgeInsets.all(14),
          children: [
            Text(
                "${displayDay(context, e['day'] as int)} · ${e['category']} · ${e['source']}"),
            Text("Paid by ${e['name']}"),
            Text(
                "Split: ${e['split_type'] ?? 'Equal'} between ${d.members.where((m) => (e['participants'] as String).split(',').contains(m['id'].toString())).map((m) => m['name']).join(', ')}"),
            if (e['split_type'] != 'Equal')
              Text(
                  "Allocations (${e['split_type'] == 'Fixed' ? 'paise' : 'hundredths of a percent'}): ${e['split_data']}"),
            if (d.trip['actor'] == d.trip['treasurer'] &&
                (e['status'] == 'Pending' ||
                    (e['status'] == 'Approved' && allocationError(e) != null)))
              TextButton(
                  onPressed: () => correctSplit(e, d),
                  child: const Text('Correct split')),
            if (e['notes'] != '') Text(e['notes'] as String),
            if (e['attached'] == 1)
              TextButton(
                  onPressed: () async {
                    try {
                      final bytes = await TripBook(
                              await ref.read(databaseProvider.future))
                          .receipt(id, e['id'] as int);
                      if (mounted && bytes != null) {
                        showDialog(
                            context: context,
                            builder: (d) => AlertDialog(
                                    title: const Text('Receipt'),
                                    content: Image.memory(bytes),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(d),
                                          child: const Text('Close'))
                                    ]));
                      }
                    } catch (_) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Could not load receipt.')));
                      }
                    }
                  },
                  child: const Text('View receipt')),
            if (review &&
                d.trip['actor'] == d.trip['treasurer'] &&
                d.trip['status'] == 'Active' &&
                e['status'] == 'Pending')
              Wrap(children: [
                for (final decision in ['Approved', 'Rejected'])
                  TextButton(
                      onPressed: () => confirm(
                          decision == 'Approved'
                              ? 'Approve expense?'
                              : 'Reject expense?',
                          e['title'] as String,
                          (b) => b.review(id, e['id'] as int, decision)),
                      child:
                          Text(decision == 'Approved' ? 'Approve' : 'Reject'))
              ])
          ]));
  // Load the trip and display the selected section with navigation back to the overview.
  @override
  Widget build(BuildContext context) => ref.watch(tripData(id)).when(
      loading: () => Scaffold(
          appBar: SpendlyAppBar(backFallback: backDestination),
          body: const Center(child: CircularProgressIndicator())),
      error: (_, __) => PageBody([
            Retry(() => ref.invalidate(tripData(id))),
            TextButton(
                onPressed: () => context.go('/groups'),
                child: const Text('View all trips')),
          ],
          appBar: SpendlyAppBar(backFallback: backDestination),
          footer: const FinanceNav(3)),
      data: (d) {
        final t = d.trip, active = t['status'] == 'Active';
        final actor = d.members.firstWhere((m) => m['id'] == t['actor']);
        final titles = {
          'members': 'Members & contributions',
          'submit': 'Submit group expense',
          'review': 'Review expenses',
          'history': 'Group activity'
        };
        return PageBody([
          Heading(
              titles[widget.section] ?? t['name'] as String,
              widget.section == 'overview'
                  ? "${displayDay(context, t['start'] as int)} – ${displayDay(context, t['end'] as int)} · ${t['people']} members"
                  : t['name'] as String),
          if (widget.section == 'overview') ...[
            InfoCard('${rupees(balance(t))} available',
                'Contributions less approved pool spending and refunds',
                dark: true),
            Text("${t['status']} · Treasurer: ${t['keeper']}"),
            if (t['description'] != '') Text(t['description'] as String),
            InfoCard('Total contributions · ${rupees(t['collected'] as int)}',
                'Approved expenses · ${rupees(t['spent'] as int)}'),
            for (final tool in [
              ('Members & contributions', 'members'),
              ('Review expenses (${t['pending']} pending)', 'review'),
              ('Group activity', 'history')
            ])
              ListTile(
                  title: Text(tool.$1),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open(tool.$2)),
            ListTile(
                title: const Text('Trip report'),
                onTap: () => context.push('/reports?trip=$id')),
            ListTile(
                title: const Text('Settlements'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/groups/$id/settlements')),
            if (active)
              FilledButton(
                  onPressed: () => open('submit'),
                  child: const Text('Add trip expense')),
            TextButton(
                onPressed: () => editTrip(context, ref, t),
                child: const Text('Edit trip')),
            const Text('Recent group spending'),
            for (final e in d.expenses.take(5)) expense(e, d)
          ],
          if (widget.section == 'members') ...members(d, active),
          if (widget.section == 'submit')
            if (active)
              SubmitExpense(d, onSave: write)
            else
              const Text('Reopen this trip to submit expenses.'),
          if (widget.section == 'review') ...[
            InfoCard("${t['pending']} pending review",
                "Treasurer: ${t['keeper']} · Acting as ${actor['name']}"),
            const Text(
                'Local workflow on this device. Anyone using this guest profile can switch members.'),
            if (active)
              InputDecorator(
                  decoration:
                      const InputDecoration(labelText: 'Act as local member'),
                  child: DropdownButton<int>(
                      value: t['actor'] as int,
                      isExpanded: true,
                      items: [
                        for (final m
                            in d.members.where((m) => m['active'] == 1))
                          DropdownMenuItem(
                              value: m['id'] as int,
                              child: Text(m['name'] as String))
                      ],
                      onChanged: (v) {
                        if (v != null && v != t['actor']) {
                          confirm(
                              'Switch local member?',
                              'This changes who is acting on this device.',
                              (b) => b.memberAction(id, v, 'Act as'));
                        }
                      })),
            choice(
                'Review status',
                reviewFilter,
                ['Pending', 'Approved', 'Rejected'],
                (v) => setState(() => reviewFilter = v)),
            for (final e
                in d.expenses.where((e) => e['status'] == reviewFilter))
              expense(e, d, review: true),
            if (!d.expenses.any((e) => e['status'] == reviewFilter))
              Text('No ${reviewFilter.toLowerCase()} expenses.')
          ],
          if (widget.section == 'history') ...[
            choice(
                'Activity filter',
                filter,
                [
                  'All',
                  'Trip',
                  'Members',
                  'Contributions',
                  'Expenses',
                  'Reviews',
                  'Settlement'
                ],
                (v) => setState(() => filter = v)),
            for (final e in d.events
                .where((r) => filter == 'All' || r['kind'] == filter))
              Card(
                  child: ExpansionTile(
                      title: Text(e['action'] as String),
                      subtitle: Text(
                          "${e['actor']} · ${DateTime.fromMillisecondsSinceEpoch(e['time'] as int).toLocal().toString().split('.').first}"),
                      children: [
                    ListTile(title: Text(e['details'] as String))
                  ]))
          ]
        ],
          appBar: SpendlyAppBar(backFallback: backDestination),
          footer: const FinanceNav(3));
      });

  // From a section return to this trip, and from the overview return to Groups.
  String get backDestination =>
      widget.section == 'overview' ? '/groups' : '/groups/$id';
}

// Collect a local group purchase and pass it to the parent through onSave.
class SubmitExpense extends StatefulWidget {
  const SubmitExpense(this.data, {super.key, required this.onSave});
  final TripData data;
  final Future<void> Function(Future<void> Function(TripBook)) onSave;
  // Create a fresh draft for this submission.
  @override
  State<SubmitExpense> createState() => _SubmitExpenseState();
}

// Keep the amount, funding source, selected participants and optional receipt together.
class _SubmitExpenseState extends State<SubmitExpense> {
  final form = GlobalKey<FormState>();
  String title = '',
      notes = '',
      category = 'Food',
      source = 'Personal',
      error = '',
      splitType = 'Equal',
      splitData = '';
  int amount = 0, day = dayKey(DateTime.now());
  late int payer = widget.data.trip['actor'] as int;
  late final selected = _activeParticipants.map((m) => m.id).toSet();
  Uint8List? receipt;
  bool busy = false;

  // Limit the participant choices to active members of the loaded trip.
  List<({int id, String name})> get _activeParticipants => widget.data.members
      .where((m) => m['active'] == 1)
      .map((m) => (id: m['id'] as int, name: m['name'] as String))
      .toList();

  // Build the form and validate the participant split before submitting the draft.
  @override
  Widget build(BuildContext context) => Form(
      key: form,
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            tripText('Expense title', '', (s) => title = s, required: true),
            moneyField(null, (v) => setState(() => amount = v)),
            DropdownButtonFormField<int>(
                value: payer,
                decoration: const InputDecoration(labelText: 'Paid by'),
                items: [
                  for (final m
                      in widget.data.members.where((m) => m['active'] == 1))
                    DropdownMenuItem(
                        value: m['id'] as int, child: Text(m['name'] as String))
                ],
                onChanged: (v) => setState(() => payer = v!)),
            choice('Category', category, categories.keys.toList(),
                (v) => category = v),
            choice('Payment source', source, ['Personal', 'Pool'],
                (v) => source = v),
            dayField('Expense date', day, (v) => day = v),
            tripText('Notes', '', (v) => notes = v),
            const Text('Split between'),
            Wrap(spacing: 8, children: [
              for (final m in _activeParticipants)
                FilterChip(
                    label: Text(m.name),
                    selected: selected.contains(m.id),
                    onSelected: (include) => setState(() {
                          if (include) {
                            selected.add(m.id);
                          } else {
                            selected.remove(m.id);
                          }
                        }))
            ]),
            SplitPicker(
              key: ValueKey(_activeParticipants
                  .where((m) => selected.contains(m.id))
                  .map((m) => m.id)
                  .join(',')),
              participants: _activeParticipants
                  .where((m) => selected.contains(m.id))
                  .toList(),
              totalAmount: amount,
              onChanged: (t, d) {
                splitType = t;
                splitData = d;
              },
            ),
            OutlinedButton(
                onPressed: () async {
                  try {
                    final bytes = await pickReceipt();
                    if (mounted && bytes != null) {
                      setState(() => receipt = bytes);
                    }
                  } catch (_) {
                    if (mounted) {
                      setState(
                          () => error = 'Choose a PNG or JPEG under 5 MB.');
                    }
                  }
                },
                child: Text(
                    receipt == null ? 'Attach receipt' : 'Replace receipt')),
            const InfoCard('Approval workflow',
                'Pending expenses are excluded from finalized totals.'),
            if (error.isNotEmpty) Text(error),
            FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (!form.currentState!.validate()) return;
                        setState(() => busy = true);
                        try {
                          await widget.onSave((b) => b.submit(
                              widget.data.trip['id'] as int,
                              payer,
                              title,
                              category,
                              source,
                              amount,
                              day,
                              notes,
                              receipt,
                              participants: _activeParticipants
                                  .where((m) => selected.contains(m.id))
                                  .map((m) => m.id)
                                  .toList(),
                              splitType: splitType,
                              splitData: splitData));
                          if (context.mounted) {
                            backTo(
                                context, '/groups/${widget.data.trip['id']}');
                          }
                        } catch (e) {
                          if (mounted) {
                            setState(() => error = e is FormatException
                                ? e.message
                                : 'Could not submit expense. Please retry.');
                          }
                        } finally {
                          if (mounted) setState(() => busy = false);
                        }
                      },
                child: const Text('Submit for approval'))
          ]
              .map((field) => Padding(
                  padding: const EdgeInsets.only(bottom: 12), child: field))
              .toList()));
}
