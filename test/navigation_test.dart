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
  testWidgets('Home header and tabs stay fixed and Profile returns to the same scroll position',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides: [
      dashboardProvider.overrideWith((_) async =>
          (name: 'Guest', budget: 500, spent: 100, recent: <RowData>[])),
      loansProvider.overrideWith((_) async => []),
      schedulesProvider.overrideWith((_) async => []),
    ], child: const Spendly()));
    await tester.pumpAndSettle();

    final brand = find.descendant(
        of: find.byType(AppBar), matching: find.byType(Image));
    final shortcut = find.byTooltip('Open Profile & Settings');
    final tabs = find.byType(BottomNavigationBar);
    final list = find.byType(ListView);
    final logoRect = tester.getRect(brand);
    final buttonRect = tester.getRect(shortcut);
    final tabRect = tester.getRect(tabs);
    expect(logoRect.top, greaterThanOrEqualTo(24));
    expect(logoRect.right, lessThan(buttonRect.left));
    expect(buttonRect.size.shortestSide, greaterThanOrEqualTo(48));
    expect(tester.getRect(list).top, greaterThanOrEqualTo(buttonRect.bottom));
    expect(tester.getRect(list).bottom, lessThanOrEqualTo(tabRect.top));

    final position = tester.state<ScrollableState>(find.descendant(
        of: list, matching: find.byType(Scrollable))).position;
    await tester.drag(list, const Offset(0, -420));
    await tester.pumpAndSettle();
    final offset = position.pixels;
    expect(offset, greaterThan(0));
    expect(tester.getRect(brand), logoRect);
    expect(tester.getRect(shortcut), buttonRect);
    expect(tester.getRect(tabs), tabRect);

    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(find.text('Profile & settings'), findsOneWidget);
    expect(shortcut, findsNothing);
    expect(find.byType(AppBar), findsOneWidget);
    expect(tester.widget<BottomNavigationBar>(tabs).currentIndex, 4);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(shortcut.hitTestable(), findsOneWidget);
    expect(tester.widget<BottomNavigationBar>(tabs).currentIndex, 0);
    expect(position.pixels, offset);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Expense form keeps its header, draft and Save action across Profile and Back',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides: [
      expenseProvider(1).overrideWith((_) async => {
            'id': 1, 'title': 'Bus fare', 'amount': 100, 'category': 'Travel',
            'occurred': 0, 'payment': 'Cash', 'notes': '',
          }),
      dashboardProvider.overrideWith((_) async =>
          (name: 'Guest', budget: 500, spent: 0, recent: <RowData>[])),
      loansProvider.overrideWith((_) async => []),
      schedulesProvider.overrideWith((_) async => []),
    ], child: const Spendly()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Add expense'), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    final header = tester.getRect(find.byType(AppBar));
    await tester.enterText(find.byType(TextFormField).at(1), 'Test lunch');
    final save = find.text('Save expense');
    await tester.ensureVisible(save);
    final shortcut = find.byTooltip('Open Profile & Settings');
    expect(tester.getRect(find.byType(AppBar)), header);
    expect(save.hitTestable(), findsOneWidget);
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(find.text('Profile & settings'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsOneWidget);
    expect(find.text('Test lunch'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/');

    router.push('/expenses/1');
    await tester.pumpAndSettle();
    expect(find.text('Transaction details'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Edit expense'), 180);
    expect(tester.getRect(find.byType(AppBar)), header);
    await tester.tap(find.text('Edit expense'));
    await tester.pumpAndSettle();
    expect(find.text('Edit expense'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Edit expense').hitTestable(), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/');
  });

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
