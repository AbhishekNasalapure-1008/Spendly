// FACULTY EXPLANATION:
// "I keep the lending and borrowing forms here and let LoanBook enforce the repayment
// rules."
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import '../personal/layout.dart';
import '../personal/ledger.dart';
import 'loan_book.dart';
import 'forms.dart';

// Display local loans and the actions available for each agreement.
class Loans extends ConsumerWidget {
  const Loans({super.key});
  // Open a new or prefilled loan dialog and send the completed values to LoanBook.
  Future<void> edit(BuildContext context, WidgetRef ref,
      [RowData? loan]) async {
    final book = LoanBook(await ref.read(databaseProvider.future));
    if (!context.mounted) return;
    var person = loan?['person'] as String? ?? '',
        direction = loan?['direction'] as String? ?? 'Lent',
        notes = loan?['notes'] as String? ?? '';
    var amount = loan?['amount'] as int? ?? 0,
        started = loan?['started'] as int? ?? dayKey(DateTime.now()),
        due = loan?['due'] as int? ?? dayKey(DateTime.now());
    await showDialog(
        context: context,
        builder: (_) => PlanningForm(
            title: loan == null ? 'Record loan' : 'Edit loan',
            fields: [
              choice('Direction', direction, ['Lent', 'Borrowed'],
                  (v) => direction = v),
              TextFormField(
                  initialValue: person,
                  decoration: const InputDecoration(labelText: 'Other person'),
                  onChanged: (v) => person = v,
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Enter a name' : null),
              moneyField(loan?['amount'] as int?, (v) => amount = v),
              dayField('Loan date', started, (v) => started = v),
              dayField('Due date', due, (v) => due = v),
              TextFormField(
                  initialValue: notes,
                  decoration:
                      const InputDecoration(labelText: 'Notes (optional)'),
                  onChanged: (v) => notes = v)
            ],
            save: () async {
              await book.save({
                'direction': direction,
                'person': person.trim(),
                'amount': amount,
                'started': started,
                'due': due,
                'notes': notes.trim()
              }, id: loan?['id'] as int?);
              ref.read(changes.notifier).state++;
            }));
  }

  // Collect the repayment amount and day for the selected loan.
  Future<void> repay(BuildContext context, WidgetRef ref, RowData loan) async {
    var amount = outstanding(loan), day = dayKey(DateTime.now()), notes = '';
    await showDialog(
        context: context,
        builder: (_) => PlanningForm(
            title: 'Record repayment',
            fields: [
              Text('Outstanding · ${rupees(outstanding(loan))}'),
              moneyField(amount, (v) => amount = v),
              dayField('Repayment date', day, (v) => day = v),
              TextFormField(
                  decoration:
                      const InputDecoration(labelText: 'Repayment note'),
                  onChanged: (v) => notes = v)
            ],
            save: () async {
              await LoanBook(await ref.read(databaseProvider.future))
                  .repay(loan['id'] as int, amount, day, notes.trim());
              ref.read(changes.notifier).state++;
            }));
  }

  // Watch loan data and display totals, status, individual records and actions.
  @override
  Widget build(BuildContext context, WidgetRef ref) => PageBody([
        const Heading('Loans & borrowing', 'Keep every repayment clear.'),
        ref.watch(loansProvider).when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => Retry(() => ref.invalidate(loansProvider)),
            data: (rows) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InfoCard('${rupees(loanTotal(rows, 'Lent'))} to receive',
                          '${rupees(loanTotal(rows, 'Borrowed'))} to repay',
                          dark: true),
                      const Text('People & balances',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 12),
                      if (rows.isEmpty)
                        const InfoCard('No loans yet',
                            'Record a loan to start tracking repayments.'),
                      for (final row in rows)
                        Card(
                            color: Colors.white,
                            elevation: 0,
                            child: ExpansionTile(
                                key: PageStorageKey('loan-${row['id']}'),
                                title: Text(
                                    '${row['direction'] == 'Lent' ? "${row['person']} owes you" : "You owe ${row['person']}"}   ${rupees(outstanding(row))}'),
                                subtitle: Text(
                                    '${loanStatus(row, dayKey(DateTime.now()))} · Due ${displayDay(context, row['due'] as int)}'),
                                expandedCrossAxisAlignment:
                                    CrossAxisAlignment.start,
                                childrenPadding: const EdgeInsets.all(16),
                                children: [
                                  Text(
                                      '${row['direction']} ${rupees(row['amount'] as int)} on ${displayDay(context, row['started'] as int)}'),
                                  Text(
                                      'Repaid · ${rupees(row['paid'] as int)}'),
                                  if (row['notes'] != '')
                                    Text(row['notes'] as String),
                                  const Divider(),
                                  const Text('Repayment history'),
                                  RepaymentHistory(row['id'] as int),
                                  if (row['closed'] == 0)
                                    Wrap(children: [
                                      TextButton(
                                          onPressed: () =>
                                              edit(context, ref, row),
                                          child: const Text('Edit loan')),
                                      if (outstanding(row) > 0)
                                        TextButton(
                                            onPressed: () =>
                                                repay(context, ref, row),
                                            child:
                                                const Text('Record repayment'))
                                      else
                                        TextButton(
                                            onPressed: () async {
                                              try {
                                                await LoanBook(await ref.read(
                                                        databaseProvider
                                                            .future))
                                                    .close(row['id'] as int);
                                                ref
                                                    .read(changes.notifier)
                                                    .state++;
                                              } catch (_) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(const SnackBar(
                                                          content: Text(
                                                              'Could not close loan. Please retry.')));
                                                }
                                              }
                                            },
                                            child: const Text('Close loan'))
                                    ])
                                ])),
                      FilledButton(
                          onPressed: () => edit(context, ref),
                          child: const Text('Record loan'))
                    ]))
      ],
          appBar: const SpendlyAppBar(backFallback: '/'),
          footer: const FinanceNav(0));
}

// This widget receives the loan ID whose payments should be shown.
class RepaymentHistory extends ConsumerWidget {
  const RepaymentHistory(this.id, {super.key});
  final int id;
  // Watch repayments for that ID and display the history as it loads.
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(repaymentsProvider(id)).when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => Retry(() => ref.invalidate(repaymentsProvider(id))),
          data: (rows) =>
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (rows.isEmpty) const Text('No repayments recorded.'),
                for (final r in rows)
                  Text(
                      '${displayDay(context, r['day'] as int)} · ${rupees(r['amount'] as int)}  ${r['notes']}')
              ]));
}
