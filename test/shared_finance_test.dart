import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:spendly/features/groups/shared_trip_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendly/features/groups/shared_finance.dart';

class FinanceStub extends Fake implements SharedTripStore {
  bool offline = true;
  final events = StreamController<void>.broadcast();
  @override
  Stream<void> financeChanges(String trip, String uid) => events.stream;
  @override
  Future<CloudRow> financeSnapshot(String trip) async {
    if (offline) throw StateError('offline');
    return {
      'balances': [],
      'expenses': [],
      'activity': [],
      'payments': [],
      'contributions': []
    };
  }
}

void main() {
  testWidgets('finance refreshes after reconnect and detaches when user leaves',
      (tester) async {
    final store = FinanceStub();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: SharedFinance(
                    store: store,
                    trip: const {
                      'id': 'trip',
                      'treasurer_id': 'a',
                      'members': []
                    },
                    uid: 'a')))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Finances unavailable'), findsOneWidget);
    expect(store.events.hasListener, true);
    store.offline = false;
    store.events.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Record contribution'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(store.events.hasListener, false);
    await store.events.close();
  });
  test('pool and peer recommendations exactly cover every balance', () {
    final accounts = <String?, BigInt>{
      null: BigInt.from(-700),
      'a': BigInt.from(900),
      'b': BigInt.from(-250),
      'c': BigInt.from(50)
    };
    final remaining = Map.of(accounts);
    for (final payment in suggestions(accounts)) {
      expect(payment.amount.isNegative, false);
      remaining[payment.from] = remaining[payment.from]! + payment.amount;
      remaining[payment.to] = remaining[payment.to]! - payment.amount;
    }
    expect(remaining.values.every((v) => v == BigInt.zero), true);
  });
  test('large aggregate amounts retain every paise', () {
    expect(bigRupees(BigInt.parse('-900719925474099199')),
        '-₹9007199254740991.99');
  });
  test('receipt accepts PNG and JPEG signatures and rejects other bytes', () {
    expect(receiptType(Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10])),
        'image/png');
    expect(receiptType(Uint8List.fromList([255, 216, 255])), 'image/jpeg');
    expect(() => receiptType(Uint8List(4)), throwsFormatException);
  });
  test('independent financial requests have distinct UUIDs', () {
    final ids = List.generate(100, (_) => financeRequestId());
    expect(ids.toSet().length, 100);
    expect(
        ids.every((id) => RegExp(
                r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$')
            .hasMatch(id)),
        true);
  });
}
