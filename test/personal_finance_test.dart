import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';
import 'package:spendly/core/store.dart';
import 'package:spendly/core/schema.dart';
import 'package:spendly/features/personal/ledger.dart';
import 'package:spendly/features/personal/budgets.dart';

void main() {
  test(
      'upgrade retains guest records; edits refresh totals, limits and history',
      () async {
    if (Platform.isWindows) {
      open.overrideFor(
          OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
    }
    final factory = createDatabaseFactoryFfi(noIsolate: true);
    final dir = await Directory.systemTemp.createTemp('spendly-test');
    addTearDown(() => dir.delete(recursive: true));
    final file = '${dir.path}/test.db';
    var db = await factory.openDatabase(file,
        options: OpenDatabaseOptions(
            version: 1,
            onCreate: (db, _) async {
              await db.execute(
                  'CREATE TABLE profile(id INTEGER PRIMARY KEY,name TEXT,budget INTEGER)');
              await db.execute(
                  'CREATE TABLE expenses(id INTEGER PRIMARY KEY,title TEXT,amount INTEGER,occurred INTEGER)');
              await db
                  .insert('profile', {'id': 1, 'name': 'Sam', 'budget': 10000});
              await db.insert('expenses', {
                'title': 'Books',
                'amount': 1299,
                'occurred': DateTime.now().millisecondsSinceEpoch
              });
            }));
    await db.close();
    db = await factory.openDatabase(file, options: financeSchema);
    addTearDown(db.close);
    final state = ProviderContainer(
        overrides: [databaseProvider.overrideWith((ref) async => db)]);
    addTearDown(state.dispose);
    final ledger = await state.read(ledgerProvider.future);
    Future<Dashboard> dashboard() async =>
        (await state.read<Future<Dashboard?>>(dashboardProvider.future))!;
    final before = await dashboard();
    expect([before.name, before.budget, before.spent], ['Sam', 10000, 1299]);
    expect(before.recent.single['category'], 'Other');
    final now = DateTime.now();
    final fields = {
      'title': 'Lunch',
      'amount': 1799,
      'category': 'Food',
      'payment': 'UPI',
      'notes': 'Lunch break',
      'occurred': now.millisecondsSinceEpoch
    };
    await ledger.save(fields);
    final entry = (await dashboard()).recent.first;
    final id = entry['id'] as int;
    expect((await dashboard()).spent, 3098);
    final rows = await state.read(expensesProvider.future);
    final today = DateTime(now.year, now.month, now.day);
    expect(filterExpenses(rows, 'UNC', 'Food', today, today).single['id'], id);
    expect(filterExpenses(rows, '', 'Study', null, null), isEmpty);
    expect(
        filterExpenses(
            rows, '', null, null, today.subtract(const Duration(days: 1))),
        isEmpty);
    await ledger.attach(id, Uint8List.fromList([1, 2, 3]));
    await ledger.save({
      ...fields,
      'title': 'Bus',
      'amount': 925,
      'category': 'Travel',
      'occurred': DateTime(now.year, now.month - 1, 1).millisecondsSinceEpoch
    }, id: id);
    expect((await dashboard()).spent, 1299);
    expect((await state.read(expenseProvider(id).future))!['title'], 'Bus');
    await ledger.limit(now, '', 500);
    await ledger.limit(now, 'Food', 0);
    await ledger.limit(DateTime(now.year, now.month + 1), '', 300);
    expect((await dashboard()).budget, 500);
    final current =
        await state.read(budgetProvider(DateTime(now.year, now.month)).future);
    expect(current.limits, {'': 500, 'Food': 0});
    expect(current.spent, {'Other': 1299});
    final previous = await state
        .read(budgetProvider(DateTime(now.year, now.month - 1)).future);
    expect(previous.spent, {'Travel': 925});
    expect(previous.limits, isEmpty);
    expect((await state.read(expenseProvider(id).future))!['image'],
        orderedEquals([1, 2, 3]));
    await ledger.delete(id);
    expect((await db.query('receipts')), isEmpty);
    expect(
        (await state.read(expensesProvider.future)).single['title'], 'Books');
  });
}
