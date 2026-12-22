// FACULTY EXPLANATION:
// "I filter the saved expenses here so the student can find a specific transaction."
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import 'layout.dart';
import 'ledger.dart';

// Activity keeps the current search and filter choices while the student browses.
class History extends ConsumerStatefulWidget {
  const History({super.key});
  // Create the State for this visit to transaction history.
  @override
  ConsumerState<History> createState() => _HistoryState();
}

// Hold the title query, category and date range separately from the saved records.
class _HistoryState extends ConsumerState<History> {
  String search = '';
  String? category;
  DateTimeRange? range;
  // Watch the expense list and display the matching transactions and their total.
  @override
  Widget build(BuildContext context) {
    final locale = MaterialLocalizations.of(context);
    return Scaffold(
        appBar: const SpendlyAppBar(),
        bottomNavigationBar: const FinanceNav(1),
        body: SafeArea(
            top: false,
            child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
                children: [
              const Heading('Transactions', 'Your personal spending history'),
              TextField(
                  decoration: const InputDecoration(
                      hintText: 'Search transactions',
                      prefixIcon: Icon(Icons.search)),
                  onChanged: (v) => setState(() => search = v)),
              const SizedBox(height: 12),
              SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final c in [null, ...categories.keys])
                      Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                              backgroundColor: Colors.white,
                              selectedColor: green,
                              side: BorderSide.none,
                              shape: const StadiumBorder(),
                              labelStyle: TextStyle(
                                  fontSize: 12,
                                  color: c == category ? Colors.white : ink),
                              showCheckmark: false,
                              label: Text(c ?? 'All'),
                              selected: c == category,
                              onSelected: (_) => setState(() => category = c)))
                  ])),
              Row(children: [
                Expanded(
                    child: TextButton.icon(
                        icon: const Icon(Icons.date_range),
                        label: Text(range == null
                            ? 'All dates'
                            : '${locale.formatShortDate(range!.start)} – ${locale.formatShortDate(range!.end)}'),
                        onPressed: () async {
                          final picked = await showDateRangePicker(
                              context: context,
                              firstDate: DateTime(1900),
                              lastDate: DateTime(2200),
                              initialDateRange: range);
                          if (picked != null && mounted) {
                            setState(() => range = picked);
                          }
                        })),
                if (range != null)
                  IconButton(
                      tooltip: 'Clear dates',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => range = null))
              ]),
              ref.watch(expensesProvider).when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, __) =>
                      Retry(() => ref.invalidate(expensesProvider)),
                  data: (rows) {
                    final result = filterExpenses(
                        rows, search, category, range?.start, range?.end);
                    final groups = <String, List<RowData>>{};
                    for (final row in result) {
                      groups
                          .putIfAbsent(locale.formatMonthYear(expenseDate(row)),
                              () => [])
                          .add(row);
                    }
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (result.isEmpty)
                            const Text('No matching transactions.'),
                          for (final g in groups.entries) ...[
                            Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(g.key,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold)),
                                  Text(
                                      '${rupees(g.value.fold<int>(0, (n, row) => n + (row['amount'] as int)))} total',
                                      style: const TextStyle(color: green))
                                ]),
                            for (final row in g.value) ExpenseTile(row)
                          ],
                          const SizedBox(height: 16),
                          InfoCard(
                              'Total shown',
                              rupees(result.fold<int>(
                                  0, (n, row) => n + (row['amount'] as int))))
                        ]);
                  })
            ])));
  }
}
