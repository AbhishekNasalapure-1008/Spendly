import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spendly/features/personal/history.dart';
import 'package:spendly/features/personal/ledger.dart';
import 'package:spendly/features/personal/expense_form.dart';

void main() {
  testWidgets('expense editor rejects zero and missing title', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: ExpenseForm())));
    final save = find.text('Save expense');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump();
    expect(find.textContaining('Enter a positive amount'), findsOneWidget);
    expect(find.text('Enter an expense title'), findsOneWidget);
  });
  testWidgets('history combines category and literal title search',
      (tester) async {
    final rows = [
      for (final c in ['Food', 'Travel'])
        <String, Object?>{
          'id': 1,
          'title': 'Weekend $c',
          'category': c,
          'amount': 220,
          'payment': 'Cash',
          'occurred': DateTime.now().millisecondsSinceEpoch
        }
    ];
    await tester.pumpWidget(ProviderScope(
        overrides: [expensesProvider.overrideWith((ref) async => rows)],
        child: const MaterialApp(home: History())));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Food'));
    await tester.pumpAndSettle();
    expect(find.text('Weekend Food'), findsOneWidget);
    expect(find.text('Weekend Travel'), findsNothing);
    await tester.enterText(find.byType(TextField), 'bus');
    await tester.pumpAndSettle();
    expect(find.text('No matching transactions.'), findsOneWidget);
  });
}
