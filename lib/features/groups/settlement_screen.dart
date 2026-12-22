// FACULTY EXPLANATION:
// "I show balances, suggested transfers and completed local payments on separate tabs."
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/schema.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import '../personal/layout.dart';
import '../planning/forms.dart';
import 'settlement_book.dart';
import 'trip_book.dart';

// ─── Riverpod providers ───────────────────────────────────────────────────────

// Read the selected trip’s settlement state again when trip records change.
final settlementProvider = FutureProvider.autoDispose
    .family<SettlementState, int>((ref, tripId) async {
  ref.watch(tripRevision);
  return SettlementBook(await ref.watch(databaseProvider.future)).read(tripId);
});

// ─── Settlement Screen ────────────────────────────────────────────────────────

// The route supplies the local trip whose balances are being reviewed.
class SettlementScreen extends ConsumerStatefulWidget {
  const SettlementScreen(this.tripId, {super.key});
  final int tripId;
  // Create the State that manages this trip’s tabs.
  @override
  ConsumerState<SettlementScreen> createState() => _SettlementScreenState();
}

// Coordinate tab navigation and the payment dialog.
class _SettlementScreenState extends ConsumerState<SettlementScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  // Initialize the controller that switches between the settlement tabs.
  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
  }

  // Release the tab controller when leaving the screen.
  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  // Use the trip ID passed by the parent widget.
  int get tripId => widget.tripId;

  // Advance the trip revision so listeners recalculate balances.
  void _refresh() => ref.read(tripRevision.notifier).state++;

  // Collect a transfer or pool refund and ask SettlementBook to validate it before saving.
  Future<void> _recordSettlement(SettlementState state,
      [SettlementSuggestion? hint]) async {
    // Pre-fill from suggestion if provided.
    final suggested = hint ?? state.suggestions.first;
    var fromId = suggested.fromId;
    var toId = suggested.toId;
    final requestKey = newPaymentKey();
    final names = {
      0: 'Shared pool',
      for (final b in state.balances) b.id: b.name
    };
    var amount = hint?.amount ?? 0;
    var day = dayKey(DateTime.now());
    var notes = '';

    await showDialog<void>(
        context: context,
        builder: (_) => PlanningForm(
              title: 'Record settlement',
              fields: [
                DropdownButtonFormField<int>(
                  value: fromId,
                  decoration: const InputDecoration(labelText: 'Paid by'),
                  items: [
                    if (state.poolBalance > 0)
                      const DropdownMenuItem(
                          value: 0, child: Text('Shared pool')),
                    for (final b
                        in state.balances.where((b) => b.netBalance < 0))
                      DropdownMenuItem(value: b.id, child: Text(b.name))
                  ],
                  onChanged: (v) {
                    if (v != null) fromId = v;
                  },
                ),
                DropdownButtonFormField<int>(
                  value: toId,
                  decoration: const InputDecoration(labelText: 'Paid to'),
                  items: [
                    for (final b
                        in state.balances.where((b) => b.netBalance > 0))
                      DropdownMenuItem(value: b.id, child: Text(b.name))
                  ],
                  onChanged: (v) {
                    if (v != null) toId = v;
                  },
                ),
                moneyField(hint?.amount, (v) => amount = v),
                dayField('Settlement date', day, (v) => day = v),
                TextFormField(
                  decoration: const InputDecoration(labelText: 'Notes'),
                  onChanged: (v) => notes = v,
                ),
              ],
              save: () async {
                final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                            title: const Text('Confirm payment?'),
                            content: Text(
                                '${names[fromId]} → ${names[toId]} · ${rupees(amount)}'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(dialog, false),
                                  child: const Text('Go back')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(dialog, true),
                                  child: const Text('Confirm payment'))
                            ]));
                if (confirmed != true) {
                  throw const FormatException('Payment has not been recorded.');
                }
                final db = await ref.read(databaseProvider.future);
                await SettlementBook(db).settle(
                    tripId, fromId, toId, amount, day, notes,
                    requestKey: requestKey);
                _refresh();
              },
            ));
  }

  // Watch the settlement calculation and present the three views of its result.
  @override
  Widget build(BuildContext context) {
    final async = ref.watch(settlementProvider(tripId));
    return Scaffold(
        appBar: SpendlyAppBar(backFallback: '/groups/$tripId'),
        bottomNavigationBar: const FinanceNav(3),
        body: SafeArea(
            top: false,
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Heading('Settlements', 'Who owes whom — clear it up'),
                  ])),
          TabBar(
            controller: _tab,
            tabs: const [
              Tab(text: 'Balances'),
              Tab(text: 'Suggestions'),
              Tab(text: 'History'),
            ],
          ),
          Expanded(
              child: async.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(
                      child: TextButton(
                          onPressed: _refresh,
                          child: Text(e is FormatException
                              ? e.message
                              : 'Could not load settlements. Retry'))),
                  data: (state) => TabBarView(
                        controller: _tab,
                        children: [
                          _BalancesTab(state),
                          _SuggestionsTab(state,
                              onSettle: (s) => _recordSettlement(state, s)),
                          _HistoryTab(state),
                        ],
                      ))),
        ])),
        floatingActionButton: async.valueOrNull?.suggestions.isNotEmpty == true
            ? FloatingActionButton.extended(
                onPressed: () => _recordSettlement(async.valueOrNull!),
                icon: const Icon(Icons.send_rounded),
                label: const Text('Record payment'),
                backgroundColor: green,
                foregroundColor: Colors.white,
              )
            : null);
  }
}

// ─── Balances tab ─────────────────────────────────────────────────────────────

// Display what the group and each participant have left to settle.
class _BalancesTab extends StatelessWidget {
  const _BalancesTab(this.state);
  final SettlementState state;

  // Build the trip summaries and one card per member.
  @override
  Widget build(BuildContext context) {
    final settled = state.balances.every((b) => b.netBalance == 0);
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          InfoCard(
            'Pool balance',
            '${rupees(state.poolBalance)} remaining in shared pool',
            dark: true,
          ),
          if (settled)
            const InfoCard(
                'All settled ✓', 'Net balances are zero. No transfers needed.'),
          for (final b in state.balances) _balanceCard(b),
        ]);
  }

  // Explain how one member’s payments and share produce the displayed balance.
  Widget _balanceCard(MemberBalance b) {
    final net = b.netBalance;
    final sign = net > 0 ? '+' : '';
    final color = net > 0
        ? const Color(0xff187a54)
        : net < 0
            ? Colors.red[700]!
            : Colors.grey;
    return Card(
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
            padding: const EdgeInsets.all(14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(b.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 15))),
                Text('$sign${rupees(net)}',
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 15)),
              ]),
              const SizedBox(height: 6),
              Text(
                  'Contributed ${rupees(b.contributed)} · '
                  'Paid personally ${rupees(b.paidPersonal)} · '
                  'Fair share ${rupees(b.fairShare)}',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xff76857d))),
              if (!b.active)
                const Text('(Removed member)',
                    style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey,
                        fontStyle: FontStyle.italic)),
            ])));
  }
}

// ─── Suggestions tab ──────────────────────────────────────────────────────────

// Present proposals separately from recorded payments.
class _SuggestionsTab extends StatelessWidget {
  const _SuggestionsTab(this.state, {required this.onSettle});
  final SettlementState state;
  final void Function(SettlementSuggestion) onSettle;

  // Show each proposed transfer and let the parent handle a selected payment.
  @override
  Widget build(BuildContext context) {
    if (state.suggestions.isEmpty) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('All balances are settled — nothing to transfer.',
                  textAlign: TextAlign.center)));
    }
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          const Text('Suggested payments and pool refunds',
              style: TextStyle(color: Color(0xff76857d))),
          const SizedBox(height: 8),
          for (final s in state.suggestions)
            Card(
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                    leading: const CircleAvatar(
                        backgroundColor: Color(0xffeef3f0),
                        child:
                            Icon(Icons.send_rounded, color: green, size: 20)),
                    title: Text('${s.fromName} → ${s.toName}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(rupees(s.amount)),
                    trailing: FilledButton(
                        onPressed: () => onSettle(s),
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(60, 36),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12)),
                        child: const Text('Settle')))),
        ]);
  }
}

// ─── History tab ──────────────────────────────────────────────────────────────

// Show previously recorded transfers for this trip.
class _HistoryTab extends StatelessWidget {
  const _HistoryTab(this.state);
  final SettlementState state;

  // Build the history list or the empty state for a trip with no payments.
  @override
  Widget build(BuildContext context) {
    if (state.records.isEmpty) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('No settlements recorded yet.',
                  textAlign: TextAlign.center)));
    }
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          for (final r in state.records)
            Card(
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                    leading: const CircleAvatar(
                        backgroundColor: Color(0xffeef3f0),
                        child: Icon(Icons.check_circle_outline,
                            color: green, size: 20)),
                    title: Text('${r['payer_name']} → ${r['payee_name']}',
                        style: const TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text('${rupees(r['amount'] as int)} · '
                        '${fromDay(r['day'] as int).toLocal().toString().split(' ').first}'
                        '${(r['notes'] as String).isNotEmpty ? ' · ${r['notes']}' : ''}'),
                    isThreeLine: (r['notes'] as String).isNotEmpty))
        ]);
  }
}

// ─── Split picker widget (embedded in expense submission) ─────────────────────

// Allow the parent form to collect equal, fixed or percentage shares.
/// Stateful widget to let the user choose how to split an expense.
class SplitPicker extends StatefulWidget {
  const SplitPicker({
    super.key,
    required this.participants,
    required this.totalAmount,
    required this.onChanged,
  });

  /// Active participant names in submission order.
  final List<({int id, String name})> participants;
  final int totalAmount;
  final void Function(String splitType, String splitData) onChanged;

  // Create the State that owns individual share inputs.
  @override
  State<SplitPicker> createState() => _SplitPickerState();
}

// Keep the selected split method and one set of editable values.
class _SplitPickerState extends State<SplitPicker> {
  String _type = 'Equal';
  final List<TextEditingController> _controllers = [];
  String? _error;

  // Initialize the share fields and send their starting values to the parent.
  @override
  void initState() {
    super.initState();
    _rebuildControllers();
    _emit();
  }

  // Recalculate the editor when the participant count or total changes.
  @override
  void didUpdateWidget(SplitPicker old) {
    super.didUpdateWidget(old);
    if (old.participants.length != widget.participants.length ||
        old.totalAmount != widget.totalAmount) {
      _rebuildControllers();
      _emit();
    }
  }

  // Replace obsolete text controllers when the share inputs need rebuilding.
  void _rebuildControllers() {
    for (final c in _controllers) {
      c.dispose();
    }
    _controllers.clear();
    final n = widget.participants.length;
    if (n == 0) return;

    if (_type == 'Fixed') {
      final base = widget.totalAmount ~/ n;
      final rem = widget.totalAmount % n;
      for (var i = 0; i < n; i++) {
        final v = base + (i < rem ? 1 : 0);
        _controllers.add(TextEditingController(
            text: '${v ~/ 100}.${(v % 100).toString().padLeft(2, '0')}'));
      }
    } else if (_type == 'Percent') {
      final base = 10000 ~/ n;
      final rem = 10000 % n;
      for (var i = 0; i < n; i++) {
        final v = base + (i < rem ? 1 : 0);
        _controllers
            .add(TextEditingController(text: (v / 100).toStringAsFixed(2)));
      }
    }
  }

  // Dispose each controller when leaving the split editor.
  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  // Send the selected method and encoded shares back through onChanged.
  void _emit() {
    if (_type == 'Equal') {
      setState(() => _error = null);
      widget.onChanged('Equal', '');
      return;
    }
    if (_type == 'Fixed') {
      final values = _controllers.map((c) => parsePaise(c.text) ?? 0).toList();
      final err = validateFixed(widget.totalAmount, values);
      setState(() => _error = err);
      widget.onChanged('Fixed', values.join(','));
      return;
    }
    if (_type == 'Percent') {
      // Parse percent*100 from decimal string.
      final values = _controllers.map((c) => parsePaise(c.text) ?? 0).toList();
      final err = validatePercent(values);
      setState(() => _error = err);
      widget.onChanged('Percent', values.join(','));
      return;
    }
  }

  // Render the split selector and fields for the current participants.
  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<String>(
        value: _type,
        decoration: const InputDecoration(labelText: 'Split type'),
        items: const [
          DropdownMenuItem(value: 'Equal', child: Text('Equal')),
          DropdownMenuItem(value: 'Fixed', child: Text('Fixed amounts')),
          DropdownMenuItem(value: 'Percent', child: Text('Percentage')),
        ],
        onChanged: (v) {
          if (v != null && v != _type) {
            _type = v;
            _rebuildControllers();
            _emit();
          }
        },
      ),
      if (_type == 'Equal') ...[
        const SizedBox(height: 8),
        Text('Equal split · ${widget.participants.length} members',
            style: const TextStyle(color: Color(0xff76857d))),
      ],
      if (_type != 'Equal') ...[
        const SizedBox(height: 8),
        for (var i = 0; i < widget.participants.length; i++)
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextFormField(
                controller: _controllers[i],
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: _type == 'Fixed'
                        ? '${widget.participants[i].name} (₹)'
                        : '${widget.participants[i].name} (%)'),
                onChanged: (_) => _emit(),
              )),
      ],
      if (_error != null) ...[
        const SizedBox(height: 4),
        Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
      ],
    ]);
  }
}
