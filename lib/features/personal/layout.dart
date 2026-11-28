import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import 'ledger.dart';

const categories = {
  'Food': Icons.lunch_dining,
  'Travel': Icons.directions_bus,
  'Study': Icons.menu_book,
  'Shopping': Icons.shopping_bag_outlined,
  'Fun': Icons.sports_esports_outlined,
  'Other': Icons.add,
};

void backTo(BuildContext context, String fallback) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallback);
  }
}

class FinanceNav extends StatelessWidget {
  const FinanceNav(this.selected, {super.key});
  final int selected;
  @override
  Widget build(BuildContext context) => BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          currentIndex: selected,
          selectedItemColor: green,
          onTap: (index) {
            switch (index) {
              case 0:
                context.go('/');
              case 1:
                context.go('/activity');
              case 2:
                context.push('/expenses/new');
              case 3:
                context.go('/groups');
              case 4:
                context.go('/profile');
            }
          },
          items: const [
            BottomNavigationBarItem(
                icon: Icon(Icons.home_outlined), label: 'Home'),
            BottomNavigationBarItem(
                icon: Icon(Icons.north_east), label: 'Activity'),
            BottomNavigationBarItem(icon: Icon(Icons.add), label: 'Add'),
            BottomNavigationBarItem(
                icon: Icon(Icons.groups_outlined), label: 'Groups'),
            BottomNavigationBarItem(
                icon: Icon(Icons.person_outline), label: 'Profile')
          ]);
}

class ExpenseTile extends StatelessWidget {
  const ExpenseTile(this.row, {super.key});
  final RowData row;
  @override
  Widget build(BuildContext context) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
          backgroundColor: const Color(0xffeef3f0),
          child: Icon(categories[row['category']] ?? Icons.add, color: green)),
      title: Text(row['title'] as String),
      subtitle: Text(
          '${MaterialLocalizations.of(context).formatShortDate(expenseDate(row))} · ${row['category']} · ${row['payment']}'),
      trailing: Text('−${rupees(row['amount'] as int)}'),
      onTap: () => context.push('/expenses/${row['id']}'));
}

class Retry extends StatelessWidget {
  const Retry(this.retry, {super.key});
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Center(
      child: TextButton(
          onPressed: retry,
          child: const Text('Could not load local records. Retry')));
}
