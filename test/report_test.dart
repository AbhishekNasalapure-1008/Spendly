import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';
import 'package:spendly/core/schema.dart';
import 'package:spendly/features/groups/settlement_book.dart';
import 'package:spendly/features/groups/trip_book.dart';
import 'package:spendly/features/reports/report.dart';
import 'package:spendly/features/reports/report_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Database db;
  late DatabaseFactory factory;
  Future<FinanceReport> personal() =>
      ReportBook(db).personal(DateTime(2026, 1, 30), DateTime(2026, 2, 2));
  setUp(() async {
    if (Platform.isWindows) {
      open.overrideFor(
          OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
    }
    dir = await Directory.systemTemp.createTemp('spendly-report');
    factory = createDatabaseFactoryFfi(noIsolate: true);
    db = await factory.openDatabase('${dir.path}/test.db',
        options: financeSchema);
    await db.insert('profile', {'id': 1, 'name': 'Guest', 'budget': 0});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  test(
      'inclusive local dates, partial months, ranked categories and budget comparisons',
      () async {
    for (final (date, category, amount) in [
      (DateTime(2026, 1, 29, 23, 59), 'Food', 99),
      (DateTime(2026, 1, 30), 'Travel', 201),
      (DateTime(2026, 2, 1), 'Food', 150),
      (DateTime(2026, 2, 2, 23, 59), 'Travel', 200),
      (DateTime(2026, 2, 3), 'Food', 777)
    ]) {
      await db.insert('expenses', {
        'title': 'Item',
        'category': category,
        'occurred': date.millisecondsSinceEpoch,
        'amount': amount
      });
    }
    for (final (category, amount) in [('', 400), ('Food', 100)]) {
      await db.insert(
          'budgets', {'month': 202602, 'category': category, 'amount': amount});
    }
    final r = await personal();
    expect(r.section('Summary').single.amount, 551);
    expect(r.section('Monthly trend').map((l) => l.amount), [201, 350]);
    expect(r.section('Categories').map((l) => (l.label, l.amount)),
        [('Travel', 401), ('Food', 150)]);
    expect(r.section('Monthly budget').map((l) => l.amount), [400, 100]);
    expect(
        r.section('Budget actual in range').map((l) => l.amount), [350, 150]);
    expect(r.section('Transactions').length, 3);
  });
  test(
      'outstanding principal and next scheduled charges remain separate from posted spending',
      () async {
    for (final direction in ['Borrowed', 'Lent']) {
      final id = await db.insert('loans', {
        'direction': direction,
        'person': 'Member',
        'amount': 5001,
        'started': 20260101,
        'due': 20260201,
        'notes': ''
      });
      await db.insert('repayments',
          {'loan': id, 'day': 20260102, 'amount': 2, 'notes': ''});
    }
    await db.insert('schedules', {
      'title': 'Rent',
      'category': 'Other',
      'amount': 10000,
      'start': 20260301,
      'next_day': 20260301,
      'status': 'Active',
      'frequency': 'Monthly'
    });
    final r = await personal();
    expect(r.section('Current loans').map((l) => l.amount), [4999, 4999]);
    expect(r.section('Scheduled next payments').single.amount, 10000);
    expect(r.section('Summary').single.amount, 0);
  });
  test(
      'group report reuses settled balances, approved shares, refund and peer history',
      () async {
    final b = TripBook(db), id = await b.create('Goa', '', 20261001, 20261005);
    await b.member(id, 'B');
    final members = (await b.read(id)).members, a = members.first['id'] as int;
    await b.contribute(id, a, 10050, 20261001, 'PRIVATE');
    await b.submit(
        id, a, 'Cab', 'Travel', 'Pool', 2525, 20261001, 'PRIVATE', null);
    await b.review(id, 1, 'Approved');
    await b.submit(
        id, a, 'Pending', 'Travel', 'Personal', 1000, 20261001, '', null);
    final book = SettlementBook(db);
    for (final s in (await book.read(id)).suggestions) {
      await book.settle(id, s.fromId, s.toId, s.amount, 20261001, 'PRIVATE');
    }
    final r = await ReportBook(db).group(id);
    expect(r.section('Trip overview').map((l) => l.amount),
        [2525, 0, 2525, 10050, 0]);
    expect(r.section('Member balances').map((l) => l.amount), [0, 0]);
    expect(r.section('Expense allocations').map((l) => l.amount), [1263, 1262]);
    expect(r.section('Approved expenses').single.label, 'Cab');
    expect(r.section('Pool refunds').single.amount, 7525);
    expect(r.section('Completed peer payments').single.amount, 1262);
    expect(utf8.decode(csvReport(r)), isNot(contains('PRIVATE')));
  });
  test('empty report exports readable PDF and numeric zero CSV', () async {
    final r = await personal();
    expect(r.section('Transactions'), isEmpty);
    final bytes = await pdfReport(r);
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(latin1.decode(bytes), contains('%%EOF'));
    expect(utf8.decode(csvReport(r)),
        contains('"Total spending","","","","",0.00'));
  });
  test(
      'CSV preserves quoted fields and exact decimals and neutralizes formulas',
      () {
    final r = FinanceReport('Title', 'Guest', 'Range', 'file', [
      const ReportLine('Transactions', '=Cost, "A"', 10001),
      const ReportLine('Member balances', 'A', -5)
    ]);
    final lines = const LineSplitter().convert(utf8.decode(csvReport(r)));
    final cell = RegExp(r'"((?:[^"]|"")*)"|([^,]+)');
    final parsed = cell
        .allMatches(lines[1])
        .map((m) => (m[1] ?? m[2]!).replaceAll('""', '"'))
        .toList();
    expect(parsed.length, 10);
    expect(parsed[4], "'=Cost, \"A\"");
    expect(parsed.last, '100.01');
    expect(lines.last.endsWith(',-0.05'), isTrue);
  });
  test('edited profile is used in a report after database reopen', () async {
    await db.update('profile', {'name': 'Asha'});
    await db.close();
    db = await factory.openDatabase('${dir.path}/test.db',
        options: financeSchema);
    expect((await personal()).subject, 'Asha');
  });
}
