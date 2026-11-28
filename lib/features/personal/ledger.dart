import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/store.dart';
import '../../core/schema.dart';

const payments = ['UPI', 'Cash', 'Card', 'Bank transfer', 'Unspecified'];
typedef RowData = Map<String, Object?>;
final changes = StateProvider<int>((ref) => 0);
final ledgerProvider = FutureProvider((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return Ledger(db, () {
    ref.read(changes.notifier).state++;
    ref.invalidate(dashboardProvider);
  });
});

class Ledger {
  Ledger(this.db, this.changed);
  final Database db;
  final void Function() changed;
  Future<void> save(RowData values, {int? id}) async {
    if (id == null) {
      await db.insert('expenses', values);
    } else if (await db
            .update('expenses', values, where: 'id=?', whereArgs: [id]) !=
        1) {
      throw StateError('Expense no longer exists');
    }
    changed();
  }

  Future<void> delete(int id) async {
    await db.delete('expenses', where: 'id=?', whereArgs: [id]);
    changed();
  }

  Future<void> limit(DateTime month, String category, int amount) async {
    await db.insert('budgets',
        {'month': monthKey(month), 'category': category, 'amount': amount},
        conflictAlgorithm: ConflictAlgorithm.replace);
    changed();
  }

  Future<void> attach(int id, Uint8List bytes) async {
    await db.insert('receipts', {'expense': id, 'image': bytes},
        conflictAlgorithm: ConflictAlgorithm.replace);
    changed();
  }
}

final expensesProvider = FutureProvider((ref) async {
  ref.watch(changes);
  return (await ref.watch(databaseProvider.future))
      .query('expenses', orderBy: 'occurred DESC, id DESC');
});
final expenseProvider =
    FutureProvider.autoDispose.family<RowData?, int>((ref, id) async {
  ref.watch(changes);
  final rows = await (await ref.watch(databaseProvider.future)).rawQuery(
      'SELECT e.*,r.image FROM expenses e LEFT JOIN receipts r ON r.expense=e.id WHERE e.id=?',
      [id]);
  return rows.firstOrNull;
});
DateTime expenseDate(RowData row) =>
    DateTime.fromMillisecondsSinceEpoch(row['occurred'] as int);
String decimalAmount(int paise) =>
    '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
List<RowData> filterExpenses(List<RowData> rows, String search,
    String? category, DateTime? start, DateTime? end) {
  final afterEnd =
      end == null ? null : DateTime(end.year, end.month, end.day + 1);
  return rows.where((row) {
    final date = expenseDate(row);
    return (row['title'] as String)
            .toLowerCase()
            .contains(search.trim().toLowerCase()) &&
        (category == null || row['category'] == category) &&
        (start == null || !date.isBefore(start)) &&
        (afterEnd == null || date.isBefore(afterEnd));
  }).toList();
}
