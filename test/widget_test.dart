import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spendly/core/store.dart';
import 'package:spendly/main.dart';

void main() {
  test('rupees round trip through integer paise', () {
    expect(parsePaise('1234567.09'), 123456709);
    expect(rupees(123456709), '₹12,34,567.09');
    for (final input in ['-1', '1.123', '1e2', '', '12a']) {
      expect(parsePaise(input), isNull);
    }
  });
  testWidgets('first launch opens guest setup', (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [dashboardProvider.overrideWith((ref) async => null)],
        child: const Spendly()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open Profile & Settings'), findsNothing);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('Continue as guest'), findsOneWidget);
    expect(find.byTooltip('Open Profile & Settings'), findsNothing);
  });
}
