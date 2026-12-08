import 'package:go_router/go_router.dart';
import '../personal/layout.dart';
import '../planning/loan_book.dart';
import '../planning/recurring.dart';
import '../planning/forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';

class Home extends ConsumerWidget {
  const Home(this.data, {super.key});
  final Dashboard data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = [
      ('Add expense', Icons.add, () => context.push('/expenses/new')),
      ('Set budget', Icons.adjust, () => context.push('/budgets')),
      ('Split bill', Icons.swap_horiz, () => context.go('/groups')),
      ('Lend / owe', Icons.north_east, () => context.push('/loans'))
    ];
    final content = <Widget>[
      const SizedBox(height: 18),
      Text('Hello, ${data.name} 👋',
          style: const TextStyle(color: muted, fontSize: 12)),
      const Text('Your money, in control.',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
      const SizedBox(height: 18),
      Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: ink, borderRadius: BorderRadius.circular(17)),
          child: DefaultTextStyle(
              style: const TextStyle(color: Colors.white),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('TOTAL SPENT THIS MONTH',
                        style: TextStyle(fontSize: 11)),
                    const SizedBox(height: 14),
                    Text(rupees(data.spent),
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 34)),
                    const SizedBox(height: 20),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Monthly budget'),
                          Text(rupees(data.budget))
                        ]),
                    const SizedBox(height: 5),
                    LinearProgressIndicator(
                        value: data.budget == 0
                            ? 0
                            : (data.spent / data.budget).clamp(0, 1).toDouble(),
                        color: const Color(0xff60c690),
                        backgroundColor: const Color(0xff38564a))
                  ]))),
      const SizedBox(height: 20),
      ListTile(
          title: const Text('Reports & insights'),
          leading: const Icon(Icons.bar_chart),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/reports')),
      const Text('Quick actions',
          style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Row(children: [
        for (final action in actions)
          Expanded(
              child: Card(
                  elevation: 0,
                  color: Colors.white,
                  child: InkWell(
                      onTap: action.$3,
                      child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Column(children: [
                            Icon(action.$2, color: green),
                            Text(action.$1,
                                style: const TextStyle(fontSize: 10))
                          ])))))
      ]),
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Flexible(
          child: Text('Recent transactions',
              style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        TextButton(
            onPressed: () => context.go('/activity'),
            child: const Text('See all'))
      ]),
      if (data.recent.isEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('Your first expense will appear here.')),
      for (final row in data.recent) ExpenseTile(row),
      const SizedBox(height: 16),
      InkWell(
          onTap: () => context.push('/loans'),
          child: InfoCard(
              'Loans & borrowing',
              ref.watch(loansProvider).when(
                  data: (rows) =>
                      '${rupees(loanTotal(rows, 'Lent'))} to receive · ${rupees(loanTotal(rows, 'Borrowed'))} to repay',
                  loading: () => 'Loading balances…',
                  error: (_, __) => 'Open loan balances'))),
      InkWell(
          onTap: () => context.push('/recurring'),
          child: InfoCard(
              'Recurring expenses',
              ref.watch(schedulesProvider).when(
                  data: (rows) {
                    final next =
                        rows.where((r) => r['status'] == 'Active').firstOrNull;
                    return next == null
                        ? 'No upcoming payments'
                        : 'Next: ${next['title']} · ${rupees(next['amount'] as int)} · ${displayDay(context, next['next_day'] as int)}';
                  },
                  loading: () => 'Loading payments…',
                  error: (_, __) => 'Open recurring expenses'))),
    ];
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 20,
        title: const BrandHeader(),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        scrolledUnderElevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              tooltip: 'Open Profile & Settings',
              onPressed: () => context.push('/profile'),
              icon: const CircleAvatar(
                radius: 17,
                backgroundColor: ink,
                child: Icon(Icons.person_outline, size: 21, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: content,
        ),
      ),
      bottomNavigationBar: const FinanceNav(0),
    );
  }
}
