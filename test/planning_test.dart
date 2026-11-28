import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';
import 'package:spendly/core/schema.dart';
import 'package:spendly/features/planning/loan_book.dart';
import 'package:spendly/features/planning/schedule_book.dart';
import 'package:spendly/features/planning/recurring.dart';

void main() {
  late Database db;
  late DatabaseFactory factory;
  late Directory dir;
  late String file;
  setUp(() async {
    if (Platform.isWindows) {
      open.overrideFor(
          OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
    }
    factory = createDatabaseFactoryFfi(noIsolate: true);
    dir = await Directory.systemTemp.createTemp('spendly-planning');
    file = '${dir.path}/test.db';
    db = await factory.openDatabase(file, options: financeSchema);
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  test('calendar anchors recover after short months and leap years', () {
    expect(nextOccurrence(20240131, 'Monthly', 20240201), 20240229);
    expect(nextOccurrence(20240131, 'Monthly', 20240301), 20240331);
    expect(nextOccurrence(20230131, 'Quarterly', 20230201), 20230430);
    expect(nextOccurrence(20240229, 'Yearly', 20250101), 20250228);
    expect(nextOccurrence(20240229, 'Yearly', 20280101), 20280229);
    expect(nextOccurrence(20241230, 'Weekly', 20250101), 20250106);
  });
  test(
      'catch-up commits once per date; edits, pause, resume, cancel and reopen',
      () async {
    final book = ScheduleBook(db);
    final rule = {
      'title': 'Fees',
      'amount': 12345,
      'category': 'Study',
      'start': 20240131,
      'frequency': 'Monthly'
    };
    await book.save(rule, 20240101);
    final id = (await book.list()).single['id'] as int;
    expect(upcoming(await book.list(), DateTime(2024, 1)),
        (amount: 12345, count: 1));
    await Future.wait([book.catchUp(20240331), book.catchUp(20240331)]);
    expect((await db.query('expenses')).length, 3);
    await db.delete('expenses',
        where: 'occurred=?',
        whereArgs: [fromDay(20240331).millisecondsSinceEpoch]);
    await book.save({...rule, 'amount': 2222}, 20240331, id: id);
    expect((await db.query('expenses')).length, 2);
    await book.changeStatus(id, 'Paused', 20240401);
    await book.catchUp(20240531);
    await book.changeStatus(id, 'Active', 20240601);
    expect((await book.list()).single['next_day'], 20240630);
    await book.catchUp(20240630);
    await book.changeStatus(id, 'Cancelled', 20240701);
    await db.close();
    db = await factory.openDatabase(file, options: financeSchema);
    expect(await ScheduleBook(db).catchUp(20250101), 0);
    final rows = await db.query('expenses', orderBy: 'occurred');
    expect(rows.map((r) => r['amount']), [12345, 12345, 2222]);
    expect((await db.query('occurrences')).length, 4);
    expect((await ScheduleBook(db).list()).single['status'], 'Cancelled');
  });
  test(
      'calendar export is one local event with an escaped title and advance alert',
      () {
    final event = reminderCalendar(
        {'id': 1, 'next_day': 20261201, 'title': 'Fees, books\nterm'},
        DateTime.utc(2026, 11, 1));
    expect(event, contains('DTSTART:20261201T090000'));
    expect(event, contains(r'SUMMARY:Fees\, books\nterm'));
    expect(event, contains('TRIGGER:-P1D'));
  });
  test(
      'loan directions, partial and final repayments, edit, archive and persistence',
      () async {
    final book = LoanBook(db);
    final loan = {
      'person': 'Alex',
      'direction': 'Lent',
      'started': 20200102,
      'due': 20200201,
      'amount': 10501,
      'notes': 'Books'
    };
    await book.save(loan);
    await book.save({...loan, 'direction': 'Borrowed', 'amount': 501});
    final id = (await book.list()).first['id'] as int;
    await book.repay(id, 3001, 20200105, 'First');
    expect(loanTotal(await book.list(), 'Lent'), 7500);
    expect(loanTotal(await book.list(), 'Borrowed'), 501);
    await expectLater(book.close(id), throwsFormatException);
    await expectLater(
        book.save({...loan, 'amount': 2000}, id: id), throwsFormatException);
    await book.save({...loan, 'amount': 10001}, id: id);
    await expectLater(
        book.repay(id, 7001, 20200106, ''), throwsFormatException);
    await book.repay(id, 7000, 20200107, 'Final');
    expect(loanStatus((await book.list()).first, 20200110), 'Repaid');
    await book.close(id);
    await db.close();
    db = await factory.openDatabase(file, options: financeSchema);
    final row = (await LoanBook(db).list()).last;
    expect(outstanding(row), 0);
    expect(loanStatus(row, 20200110), 'Closed');
    expect((await db.query('repayments')).length, 2);
  });
}
