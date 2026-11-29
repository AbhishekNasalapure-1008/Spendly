import 'package:spendly/features/reports/reports_screen.dart';
import 'package:spendly/features/groups/settlement_screen.dart';
import 'package:spendly/features/groups/settlement_book.dart';
import 'package:spendly/features/groups/trip_book.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendly/core/store.dart';
import 'package:spendly/main.dart';
import 'package:spendly/features/personal/ledger.dart';
import 'package:spendly/features/planning/loan_book.dart';
import 'package:spendly/features/planning/recurring.dart';

void main() {
  testWidgets('primary destinations highlight and Back returns home',
      (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      settlementProvider(1).overrideWith((_) async => const SettlementState(
          balances: [], suggestions: [], records: [], poolBalance: 0)),
      tripList.overrideWith((_) async => []),
      dashboardProvider.overrideWith((_) async =>
          (name: 'Guest', budget: 500, spent: 0, recent: <RowData>[])),
      expensesProvider.overrideWith((_) async => []),
      loansProvider.overrideWith((_) async => []),
      schedulesProvider.overrideWith((_) async => [])
    ], child: const Spendly()));
    await tester.pumpAndSettle();
    for (final tab in [
      ('Activity', 1),
      ('Groups', 3),
      ('Profile', 4),
      ('Home', 0),
      ('Profile', 4)
    ]) {
      await tester.tap(find.descendant(
          of: find.byType(BottomNavigationBar), matching: find.text(tab.$1)));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<BottomNavigationBar>(find.byType(BottomNavigationBar))
              .currentIndex,
          tab.$2);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/');
    await tester.ensureVisible(find.text('Reports & insights'));
    await tester.tap(find.text('Reports & insights'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportsScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    router.push('/groups/1/settlements');
    await tester.pumpAndSettle();
    expect(find.byType(SettlementScreen), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/');
  });
}
