import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';
import 'package:spendly/core/schema.dart';
import 'package:spendly/features/groups/settlement_book.dart';
import 'package:spendly/features/groups/trip_book.dart';

// ─── Helpers ──────────────────────────────────────────────────────────────────

Future<({int tripId, int alice, int bob, int carol})> _setupTrip(
    TripBook book) async {
  final tripId = await book.create('Goa', 'Beach trip', 20261001, 20261005);
  final data = await book.read(tripId);
  final alice = data.members.single['id'] as int; // the guest (creator)
  await book.member(tripId, 'Bob');
  await book.member(tripId, 'Carol');
  final data2 = await book.read(tripId);
  final bob = data2.members[1]['id'] as int;
  final carol = data2.members[2]['id'] as int;
  return (tripId: tripId, alice: alice, bob: bob, carol: carol);
}

void main() {
  if (Platform.isWindows) {
    setUpAll(() {
      open.overrideFor(
          OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
    });
  }

  late TripBook book;
  late SettlementBook sbook;
  late Directory tmpDir;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('spendly-settlement-');
    final factory = createDatabaseFactoryFfi(noIsolate: true);
    final db = await factory.openDatabase('${tmpDir.path}/test.db',
        options: financeSchema);
    await db.insert('profile', {'id': 1, 'name': 'Alice', 'budget': 0});
    book = TripBook(db);
    sbook = SettlementBook(db);
  });

  tearDown(() async {
    if (book.db.isOpen) await book.db.close();
    await tmpDir.delete(recursive: true);
  });

  // ─── Split computation ──────────────────────────────────────────────────────

  group('computeShares', () {
    test('equal split — exact division', () {
      final s = computeShares(30000, 'Equal', '', [1, 2, 3]);
      expect(s, {1: 10000, 2: 10000, 3: 10000});
    });

    test('equal split — remainder distributed deterministically', () {
      // ₹100.02 among 3: 3334, 3334, 3334  → remainder 0
      // ₹100.01 among 3: 10001 paise → 3334, 3334, 3333 (first two get +1)
      final s = computeShares(10001, 'Equal', '', [1, 2, 3]);
      expect(s.values.fold(0, (a, b) => a + b), 10001);
      expect(s[1], greaterThan(s[3]!));
      expect(s[2], greaterThan(s[3]!));
      expect(s[1], equals(s[2]));
    });

    test('fixed split — exact', () {
      final s = computeShares(9000, 'Fixed', '5000,2000,2000', [1, 2, 3]);
      expect(s, {1: 5000, 2: 2000, 3: 2000});
    });

    test('percent split — remainder distributed', () {
      // 33%, 33%, 34% of ₹100 = 3300, 3300, 3400
      final s = computeShares(10000, 'Percent', '3300,3300,3400', [1, 2, 3]);
      expect(s.values.fold(0, (a, b) => a + b), 10000);
    });

    test('percent split with rounding', () {
      // Three equal 33.33% → floor each to 3333, sum=9999, 1 remainder to idx 0
      final s = computeShares(10000, 'Percent', '3333,3333,3334', [1, 2, 3]);
      expect(s.values.fold(0, (a, b) => a + b), 10000);
    });
  });

  // ─── Validation ────────────────────────────────────────────────────────────

  group('validateFixed', () {
    test('passes when sum equals amount', () {
      expect(validateFixed(9000, [5000, 2000, 2000]), isNull);
    });
    test('fails when sum differs', () {
      expect(validateFixed(9000, [5000, 2000, 1999]), isNotNull);
    });
    test('fails on empty', () {
      expect(validateFixed(9000, []), isNotNull);
    });
  });

  group('validatePercent', () {
    test('passes when sum is 10000', () {
      expect(validatePercent([5000, 3000, 2000]), isNull);
    });
    test('fails when sum differs', () {
      expect(validatePercent([5000, 3000, 1999]), isNotNull);
    });
  });

  // ─── Balance calculation ────────────────────────────────────────────────────

  group('balances — equal split', () {
    test('equal pool expense: all balances net to zero', () async {
      final ids = await _setupTrip(book);
      // All contribute equally.
      await book.contribute(ids.tripId, ids.alice, 10000, 20261001, '');
      await book.contribute(ids.tripId, ids.bob, 10000, 20261001, '');
      await book.contribute(ids.tripId, ids.carol, 10000, 20261001, '');
      // Pool expense: ₹300 split equally among 3 → ₹100 each.
      await book.submit(ids.tripId, ids.alice, 'Hotel', 'Travel', 'Pool', 30000,
          20261001, '', null);
      // Approve.
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');

      final state = await sbook.read(ids.tripId);
      // Each contributed ₹100, owes ₹100 → net 0.
      for (final b in state.balances) {
        expect(b.netBalance, 0, reason: '${b.name} should have zero balance');
      }
      expect(state.suggestions, isEmpty);
    });

    test('personal expense: payer is owed by others', () async {
      final ids = await _setupTrip(book);
      // Alice pays ₹300 personally for all 3.
      await book.submit(ids.tripId, ids.alice, 'Dinner', 'Food', 'Personal',
          30000, 20261001, '', null);
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');

      final state = await sbook.read(ids.tripId);
      final alice = state.balances.firstWhere((b) => b.id == ids.alice);
      final bob = state.balances.firstWhere((b) => b.id == ids.bob);
      final carol = state.balances.firstWhere((b) => b.id == ids.carol);

      // ₹300 total, equal 3 ways → ₹100 each.
      // Alice paid ₹300, owes ₹100 → net +200.
      // Bob/Carol paid 0, owe ₹100 each → net -100 each.
      expect(alice.netBalance, 20000);
      expect(bob.netBalance, -10000);
      expect(carol.netBalance, -10000);
    });
  });

  group('balances — unequal fixed split', () {
    test('fixed split distributes correctly', () async {
      final ids = await _setupTrip(book);
      // ₹900 expense; Alice=₹500, Bob=₹200, Carol=₹200.
      await book.submit(ids.tripId, ids.alice, 'Hotel', 'Travel', 'Personal',
          90000, 20261001, '', null,
          splitType: 'Fixed', splitData: '50000,20000,20000');
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');

      final state = await sbook.read(ids.tripId);
      final alice = state.balances.firstWhere((b) => b.id == ids.alice);
      final bob = state.balances.firstWhere((b) => b.id == ids.bob);
      final carol = state.balances.firstWhere((b) => b.id == ids.carol);

      // Alice: paid 90000, owes 50000 → +40000.
      // Bob:   paid 0,     owes 20000 → -20000.
      // Carol: paid 0,     owes 20000 → -20000.
      expect(alice.netBalance, 40000);
      expect(bob.netBalance, -20000);
      expect(carol.netBalance, -20000);
      expect(state.suggestions.length, 2);
    });
  });

  group('balances — pending expenses excluded', () {
    test('pending expense does not affect balances', () async {
      final ids = await _setupTrip(book);
      await book.submit(ids.tripId, ids.alice, 'Pending dinner', 'Food',
          'Personal', 30000, 20261001, '', null);
      // NOT approved → no effect.
      final state = await sbook.read(ids.tripId);
      for (final b in state.balances) {
        expect(b.netBalance, 0);
      }
    });
  });

  group('pool — unused pool funds', () {
    test('unused pool appears in poolBalance', () async {
      final ids = await _setupTrip(book);
      await book.contribute(ids.tripId, ids.alice, 50000, 20261001, '');
      await book.contribute(ids.tripId, ids.bob, 30000, 20261001, '');
      // No pool expenses → entire 80000 unused.
      final state = await sbook.read(ids.tripId);
      expect(state.poolBalance, 80000);
    });
  });

  group('settlements — record and prevent overpayment', () {
    test('settles a debt and updates balances', () async {
      final ids = await _setupTrip(book);
      await book.submit(ids.tripId, ids.alice, 'Dinner', 'Food', 'Personal',
          30000, 20261001, '', null);
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');

      // Bob pays Alice ₹100.
      await sbook.settle(ids.tripId, ids.bob, ids.alice, 10000, 20261001, '');

      final state = await sbook.read(ids.tripId);
      final alice = state.balances.firstWhere((b) => b.id == ids.alice);
      final bob = state.balances.firstWhere((b) => b.id == ids.bob);
      expect(alice.netBalance, 10000); // was +20000, received 10000 → +10000
      expect(bob.netBalance, 0); // was -10000, paid 10000 → 0
      expect(state.records.length, 1);
    });

    test('prevents overpayment', () async {
      final ids = await _setupTrip(book);
      await book.submit(ids.tripId, ids.alice, 'Dinner', 'Food', 'Personal',
          30000, 20261001, '', null);
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');

      // Bob tries to overpay: debt is 10000 but pays 15000.
      await expectLater(
          sbook.settle(
              ids.tripId, ids.bob, ids.alice, 15000, 20261001, 'Overpay'),
          throwsA(isA<FormatException>()));
    });

    test('prevents duplicate settlement when already settled', () async {
      final ids = await _setupTrip(book);
      await book.submit(ids.tripId, ids.alice, 'Dinner', 'Food', 'Personal',
          30000, 20261001, '', null);
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');

      await sbook.settle(ids.tripId, ids.bob, ids.alice, 10000, 20261001, '');
      // Try to pay again when debt is 0.
      await expectLater(
          sbook.settle(ids.tripId, ids.bob, ids.alice, 1, 20261001, 'Dupe'),
          throwsA(isA<FormatException>()));
    });

    test('partial settlement reduces but does not clear balance', () async {
      final ids = await _setupTrip(book);
      await book.submit(ids.tripId, ids.alice, 'Big spend', 'Food', 'Personal',
          60000, 20261001, '', null);
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');

      // Bob owes ₹200. Pays ₹100 first.
      await sbook.settle(ids.tripId, ids.bob, ids.alice, 10000, 20261001, '');
      var state = await sbook.read(ids.tripId);
      var bob = state.balances.firstWhere((b) => b.id == ids.bob);
      expect(bob.netBalance, -10000); // still owes ₹100

      // Then pays remaining ₹100.
      await sbook.settle(ids.tripId, ids.bob, ids.alice, 10000, 20261001, '');
      state = await sbook.read(ids.tripId);
      bob = state.balances.firstWhere((b) => b.id == ids.bob);
      expect(bob.netBalance, 0);
      expect(state.records.length, 2);
    });
  });

  group('suggestions — greedy minimisation', () {
    test('two debtors one creditor → two transfers', () async {
      final ids = await _setupTrip(book);
      // Alice pays ₹300 personal for all 3 → Bob/Carol each owe ₹100.
      await book.submit(ids.tripId, ids.alice, 'Dinner', 'Food', 'Personal',
          30000, 20261001, '', null);
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');

      final state = await sbook.read(ids.tripId);
      expect(state.suggestions.length, 2);
      for (final s in state.suggestions) {
        expect(s.toId, ids.alice);
        expect(s.amount, 10000);
      }
    });
  });

  test(
      'mixed funding reconciles down to the last paise, including pool refunds',
      () async {
    final t = await _setupTrip(book);
    final id = t.tripId;
    final empty = await sbook.read(id);
    expect(empty.suggestions, isEmpty);
    await book.contribute(id, t.alice, 10050, 20261001, '');
    await book.submit(
        id, t.alice, 'Bus', 'Travel', 'Pool', 2525, 20261001, '', null);
    await book.review(id, 1, 'Approved');
    expect((await sbook.read(id)).poolBalance, 7525);
    await book.contribute(id, t.bob, 203, 20261001, '');
    await book.submit(
        id, t.carol, 'Room', 'Travel', 'Personal', 180000, 20261001, '', null);
    await book.review(id, 2, 'Approved');
    await book.submit(
        id, t.alice, 'Rejected', 'Food', 'Personal', 999, 20261001, '', null);
    await book.review(id, 3, 'Rejected');
    final state = await sbook.read(id);
    expect(state.balances.map((b) => b.fairShare), [60842, 60842, 60841]);
    expect(state.balances.fold<int>(0, (v, b) => v + b.netBalance), 7728);
    for (final s in state.suggestions) {
      expect(s.amount, greaterThan(0));
      expect(s.fromId, isNot(s.toId));
      await sbook.settle(id, s.fromId, s.toId, s.amount, 20261001, '');
    }
    final finalState = await sbook.read(id);
    expect(finalState.poolBalance, 0);
    expect(finalState.balances.every((b) => b.netBalance == 0), isTrue);
    expect(balance((await book.read(id)).trip), 0);
    await book.submit(id, t.alice, 'Cannot reuse refund', 'Food', 'Pool', 1,
        20261001, '', null);
    await expectLater(book.review(id, 4, 'Approved'), throwsFormatException);
  });

  test('partial pool refund retry records one payment and one activity',
      () async {
    final t = await _setupTrip(book);
    await book.contribute(t.tripId, t.alice, 100, 20261001, '');
    Future<void> refund() =>
        sbook.settle(t.tripId, 0, t.alice, 1, 20261001, 'refund',
            requestKey: 'same');
    await Future.wait([refund(), refund()]);
    final state = await sbook.read(t.tripId);
    expect(state.poolBalance, 99);
    expect(state.records.length, 1);
    expect(
        (await book.read(t.tripId))
            .events
            .where((r) => r['kind'] == 'Settlement')
            .length,
        1);
    await expectLater(
        sbook.settle(t.tripId, 0, t.alice, 2, 20261001, 'refund',
            requestKey: 'same'),
        throwsFormatException);
  });

  test(
      'selected members, exact rounding, invalid allocations and audited correction',
      () async {
    final t = await _setupTrip(book);
    final members = [t.carol, t.bob];
    Future<void> submit(String data) => book.submit(t.tripId, t.alice, 'Taxi',
        'Travel', 'Personal', 101, 20261001, '', null,
        participants: members, splitType: 'Percent', splitData: data);
    await expectLater(submit('5000'), throwsFormatException);
    await expectLater(submit('5000,4999'), throwsFormatException);
    await submit('5000,5000');
    expect(computeShares(101, 'Percent', '5000,5000', members),
        {t.carol: 51, t.bob: 50});
    await expectLater(sbook.updateSplit(t.tripId, 1, 'Fixed', '100,100'),
        throwsFormatException);
    await sbook.updateSplit(t.tripId, 1, 'Fixed', '100,1');
    await book.review(t.tripId, 1, 'Approved');
    expect((await sbook.read(t.tripId)).balances.map((b) => b.netBalance),
        [101, -1, -100]);
    expect(
        (await book.read(t.tripId))
            .events
            .any((r) => r['action'] == 'Split corrected'),
        isTrue);
  });

  test('upgrade populated M4 trip and preserve existing M5 peer payment',
      () async {
    final factory = createDatabaseFactoryFfi(noIsolate: true);
    final path = '${tmpDir.path}/legacy.db';
    var db = await factory.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 5,
            onCreate: (db, _) async {
              await addTrips(db);
              await db.insert('trips', {
                'id': 1,
                'name': 'Old',
                'description': '',
                'start': 1,
                'end': 1,
                'status': 'Active'
              });
              for (final id in [1, 2]) {
                await db.insert(
                    'members', {'id': id, 'trip': 1, 'name': 'Member $id'});
              }
              await db.update('trips', {'actor': 1, 'treasurer': 1});
              await db.insert('trip_expenses', {
                'id': 1,
                'trip': 1,
                'payer': 1,
                'title': 'Cab',
                'amount': 100,
                'day': 20261001,
                'category': 'Travel',
                'source': 'Personal',
                'notes': 'original',
                'participants': '1,2',
                'status': 'Approved'
              });
            }));
    await db.close();
    db = await factory.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 6, onUpgrade: (db, _, __) => addSettlements(db)));
    await db.insert('settlements', {
      'id': 7,
      'trip': 1,
      'payer': 2,
      'payee': 1,
      'amount': 12,
      'day': 20261002,
      'notes': 'cash'
    });
    await db.close();
    db = await factory.openDatabase(path, options: financeSchema);
    try {
      final state = await SettlementBook(db).read(1);
      expect(state.balances.map((b) => b.netBalance), [38, -38]);
      expect(state.records.single['id'], 7);
      expect(state.records.single['notes'], 'cash');
      expect((await db.query('trip_expenses')).single['notes'], 'original');
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await db.close();
    }
  });

  test(
      'invalid historical approved split stays intact until explicit audited repair',
      () async {
    final t = await _setupTrip(book);
    await book.submit(t.tripId, t.alice, 'Lunch', 'Food', 'Personal', 180000,
        20261001, '', null);
    await book.review(t.tripId, 1, 'Approved');
    final initial = await sbook.read(t.tripId);
    expect(initial.balances.map((b) => b.netBalance), [120000, -60000, -60000]);
    await expectLater(sbook.settle(t.tripId, t.bob, t.bob, 1, 20261001, ''),
        throwsFormatException);
    await expectLater(sbook.settle(t.tripId, t.bob, t.alice, 0, 20261001, ''),
        throwsFormatException);
    await expectLater(
        sbook.updateSplit(t.tripId, 1, 'Equal', ''), throwsFormatException);
    await book.db
        .update('trip_expenses', {'split_type': 'Fixed', 'split_data': '1,2'});
    await expectLater(sbook.read(t.tripId), throwsFormatException);
    await sbook.updateSplit(t.tripId, 1, 'Equal', '');
    expect((await sbook.read(t.tripId)).balances.map((b) => b.netBalance),
        [120000, -60000, -60000]);
    expect(
        (await book.read(t.tripId)).events.first['details'], contains('1,2'));
  });

  group('persistence — database reopen', () {
    test('settlements survive db close and reopen', () async {
      final ids = await _setupTrip(book);
      await book.submit(ids.tripId, ids.alice, 'Dinner', 'Food', 'Personal',
          30000, 20261001, '', null);
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');
      await sbook.settle(
          ids.tripId, ids.bob, ids.alice, 10000, 20261001, 'Paid');

      // Close and reopen.
      await book.db.close();
      final factory = createDatabaseFactoryFfi(noIsolate: true);
      final db2 = await factory.openDatabase('${tmpDir.path}/test.db',
          options: financeSchema);
      final state = await SettlementBook(db2).read(ids.tripId);
      expect(state.records.length, 1);
      expect(state.records.first['amount'], 10000);
      expect(state.balances.singleWhere((b) => b.id == ids.bob).netBalance, 0);
      await db2.close();
    });
  });

  group('removed member — history preserved', () {
    test('removed member balances still count', () async {
      final ids = await _setupTrip(book);
      // Bob pays ₹300 for all 3 personally.
      await book.submit(ids.tripId, ids.bob, 'Fuel', 'Travel', 'Personal',
          30000, 20261001, '', null);
      await book.memberAction(ids.tripId, ids.alice, 'Set treasurer');
      await book.memberAction(ids.tripId, ids.alice, 'Act as');
      await book.review(ids.tripId, 1, 'Approved');
      // Now remove Carol (she still owes Bob).
      await book.memberAction(ids.tripId, ids.carol, 'Remove');

      final state = await sbook.read(ids.tripId);
      final carol = state.balances.firstWhere((b) => b.id == ids.carol);
      expect(carol.netBalance, -10000); // still owes ₹100
      expect(carol.active, false);
    });
  });
}
