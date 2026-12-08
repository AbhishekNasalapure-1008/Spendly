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
    expect(tester.widget<BottomNavigationBar>(tabs).currentIndex, 4);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(shortcut.hitTestable(), findsOneWidget);
    expect(tester.widget<BottomNavigationBar>(tabs).currentIndex, 0);
    expect(position.pixels, offset);
    expect(tester.takeException(), isNull);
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
