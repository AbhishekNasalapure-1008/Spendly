import 'schema.dart';
import '../features/planning/schedule_book.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

int? parsePaise(String value) {
  final match =
      RegExp(r'^([0-9]{1,12})(?:\.([0-9]{1,2}))?$').firstMatch(value.trim());
  if (match == null) return null;
  return int.parse(match[1]!) * 100 +
      int.parse((match[2] ?? '').padRight(2, '0'));
}

String rupees(int paise) {
  if (paise < 0) return '-${rupees(-paise)}';
  final digits = (paise ~/ 100).toString();
  final split = digits.length - 3;
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && i <= split && (split - i).isEven) grouped.write(',');
    grouped.write(digits[i]);
  }
  final fraction = paise % 100;
  return '₹$grouped${fraction == 0 ? '' : '.${fraction.toString().padLeft(2, '0')}'}';
}

final databaseProvider = FutureProvider<Database>((ref) async {
  final factory = kIsWeb ? databaseFactoryFfiWeb : databaseFactory;
  final filename = kIsWeb
      ? 'spendly.db'
      : path.join(await factory.getDatabasesPath(), 'spendly.db');
  final db = await factory.openDatabase(filename, options: financeSchema);
  await ScheduleBook(db).catchUp(dayKey(DateTime.now()));
  return db;
});

typedef Dashboard = ({
  String name,
  int budget,
  int spent,
  List<Map<String, Object?>> recent
});
final dashboardProvider = FutureProvider<Dashboard?>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return db.transaction((txn) async {
    final profiles = await txn.query('profile');
    if (profiles.isEmpty) return null;
    final p = profiles.single;
    final now = DateTime.now();
    final totals = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount),0) AS total FROM expenses WHERE occurred >= ? AND occurred < ?',
        [
          DateTime(now.year, now.month).millisecondsSinceEpoch,
          DateTime(now.year, now.month + 1).millisecondsSinceEpoch
        ]);
    return (
      name: p['name'] as String,
      budget: Sqflite.firstIntValue(await txn.rawQuery(
              "SELECT amount FROM budgets WHERE month=? AND category=''",
              [monthKey(now)])) ??
          0,
      spent: totals.single['total'] as int,
      recent: await txn.query('expenses',
          orderBy: 'occurred DESC, id DESC', limit: 3)
    );
  });
});
