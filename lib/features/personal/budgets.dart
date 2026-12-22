// FACULTY EXPLANATION:
// "I compare the student’s monthly limits with expenses in the same month."
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/schema.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import 'ledger.dart';
import 'layout.dart';

typedef BudgetData = ({Map<String, int> limits, Map<String, int> spent});
// Load the selected month’s limits and spending grouped by category.
final budgetProvider =
    FutureProvider.autoDispose.family<BudgetData, DateTime>((ref, month) async {
  ref.watch(changes);
  final db = await ref.watch(databaseProvider.future);
  return db.transaction((txn) async {
    final limits = await txn
        .query('budgets', where: 'month=?', whereArgs: [monthKey(month)]);
    final sums = await txn.rawQuery(
        'SELECT category,SUM(amount) AS amount FROM expenses WHERE occurred>=? AND occurred<? GROUP BY category',
        [
          month.millisecondsSinceEpoch,
          DateTime(month.year, month.month + 1).millisecondsSinceEpoch
        ]);
    // Convert category rows into a lookup so each card can find its amount by name.
    Map<String, int> amounts(List<RowData> rows) =>
        {for (final r in rows) r['category'] as String: r['amount'] as int};
    return (limits: amounts(limits), spent: amounts(sums));
  });
});

// The selected month can change without leaving this screen.
class Budgets extends ConsumerStatefulWidget {
  const Budgets({super.key, this.selected = 0});
  final int selected;
  // Create the State that remembers which month is visible.
  @override
  ConsumerState<Budgets> createState() => _BudgetsState();
}

// Keep the month selection and coordinate budget edits.
class _BudgetsState extends ConsumerState<Budgets> {
  late DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  // Prefill the existing limit, validate the new rupee amount and save it through
  // Ledger.limit.
  Future<void> edit(String category, int? initial) async {
    var value = initial == null ? '' : decimalAmount(initial);
    final form = GlobalKey<FormState>();
    final amount = await showDialog<int>(
        context: context,
        builder: (dialog) => AlertDialog(
                title: Text(
                    category.isEmpty ? 'Monthly budget' : '$category limit'),
                content: Form(
                    key: form,
                    child: TextFormField(
                        autofocus: true,
                        initialValue: value,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Limit in rupees', prefixText: '₹ '),
                        onChanged: (s) => value = s,
                        validator: (s) => parsePaise(s ?? '') == null
                            ? 'Enter a nonnegative amount with up to two decimals'
                            : null)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () {
                        if (form.currentState!.validate()) {
                          Navigator.pop(dialog, parsePaise(value));
                        }
                      },
                      child: const Text('Save limit'))
                ]));
    if (amount == null || !mounted) return;
    final selectedMonth = month;
    try {
      await (await ref.read(ledgerProvider.future))
          .limit(selectedMonth, category, amount);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not save budget. Please retry.')));
      }
    }
  }

  // Display month controls followed by overall and category spending.
  @override
  Widget build(BuildContext context) => PageBody([
        const Heading('Budgets', 'Spend mindfully, every month.'),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(
                  () => month = DateTime(month.year, month.month - 1))),
          Text(MaterialLocalizations.of(context).formatMonthYear(month)),
          IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right),
              onPressed: () =>
                  setState(() => month = DateTime(month.year, month.month + 1)))
        ]),
        ref.watch(budgetProvider(month)).when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) =>
                Retry(() => ref.invalidate(budgetProvider(month))),
            data: (data) {
              final total = data.spent.values.fold(0, (a, b) => a + b);
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BudgetCard(
                        label: 'Monthly budget',
                        spent: total,
                        limit: data.limits[''],
                        dark: true),
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('Category limits',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16))),
                    for (final category in categories.keys)
                      BudgetCard(
                          label: category,
                          spent: data.spent[category] ?? 0,
                          limit: data.limits[category],
                          onEdit: () => edit(category, data.limits[category])),
                    FilledButton(
                        onPressed: () => edit('', data.limits['']),
                        child: Text(data.limits.containsKey('')
                            ? 'Edit monthly budget'
                            : 'Create monthly budget'))
                  ]);
            })
      ],
          appBar: SpendlyAppBar(backFallback: widget.selected == 4 ? '/profile' : '/'),
          footer: FinanceNav(widget.selected));
}

// One card compares the amount spent against a single budget limit.
class BudgetCard extends StatelessWidget {
  const BudgetCard(
      {super.key,
      required this.label,
      required this.spent,
      this.limit,
      this.onEdit,
      this.dark = false});
  final String label;
  final int spent;
  final int? limit;
  final VoidCallback? onEdit;
  final bool dark;
  // Show progress and remaining money. Spending Rs. 600 of Rs. 1,000 leaves Rs. 400.
  @override
  Widget build(BuildContext context) {
    final cap = limit;
    final over = cap != null && spent > cap;
    final ratio = cap == null || cap == 0 ? (over ? 1.0 : 0.0) : spent / cap;
    final remaining = cap == null
        ? 'No limit set'
        : over
            ? '${rupees(spent - cap)} over budget'
            : '${rupees(cap - spent)} remaining';
    return Card(
        margin: const EdgeInsets.only(bottom: 12),
        color: dark ? ink : Colors.white,
        elevation: 0,
        child: InkWell(
            onTap: onEdit,
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '$label   ${rupees(spent)}${cap == null ? ' spent' : ' / ${rupees(cap)}'}',
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: dark ? Colors.white : ink)),
                      const SizedBox(height: 8),
                      Text(
                          '${cap != null && cap > 0 ? '${(ratio * 100).round()}% used · ' : ''}$remaining',
                          style: TextStyle(
                              color: over
                                  ? (dark
                                      ? Colors.orangeAccent
                                      : Colors.red.shade800)
                                  : dark
                                      ? Colors.white
                                      : muted)),
                      if (cap != null) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                            value: ratio.clamp(0, 1).toDouble(),
                            color: over ? Colors.deepOrange : green)
                      ]
                    ]))));
  }
}
