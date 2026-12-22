// FACULTY EXPLANATION:
// "I separate expense forms from SQLite writes so a single save can update both history
// and Home."
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/store.dart';
import '../../core/schema.dart';

const payments = ['UPI', 'Cash', 'Card', 'Bank transfer', 'Unspecified'];
typedef RowData = Map<String, Object?>;
// This revision number signals that a local finance query needs fresh data.
final changes = StateProvider<int>((ref) => 0);
// Build a Ledger with the open database and a callback that refreshes dependent screens.
final ledgerProvider = FutureProvider((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return Ledger(db, () {
    ref.read(changes.notifier).state++;
    ref.invalidate(dashboardProvider);
  });
});

// The ledger owns local expense, limit and receipt writes.
class Ledger {
  Ledger(this.db, this.changed);
  final Database db;
  final void Function() changed;
  // An absent ID creates a row. An existing ID updates one expense. Notify listeners after
  // success.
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

  // Remove the expense identified by its SQLite ID and refresh observers.
  Future<void> delete(int id) async {
    await db.delete('expenses', where: 'id=?', whereArgs: [id]);
    changed();
  }

  // Save a limit for this month and category, replacing the previous amount for that pair.
  Future<void> limit(DateTime month, String category, int amount) async {
    await db.insert('budgets',
        {'month': monthKey(month), 'category': category, 'amount': amount},
        conflictAlgorithm: ConflictAlgorithm.replace);
    changed();
  }

  // Link the selected image bytes to one expense, replacing its prior receipt.
  Future<void> attach(int id, Uint8List bytes) async {
    await db.insert('receipts', {'expense': id, 'image': bytes},
        conflictAlgorithm: ConflictAlgorithm.replace);
    changed();
  }
}

// Watch the revision and return expenses newest first, breaking date ties by ID.
final expensesProvider = FutureProvider((ref) async {
  ref.watch(changes);
  return (await ref.watch(databaseProvider.future))
      .query('expenses', orderBy: 'occurred DESC, id DESC');
});
// Load a single expense by ID. A left join also returns expenses without receipts.
final expenseProvider =
    FutureProvider.autoDispose.family<RowData?, int>((ref, id) async {
  ref.watch(changes);
  final rows = await (await ref.watch(databaseProvider.future)).rawQuery(
      'SELECT e.*,r.image FROM expenses e LEFT JOIN receipts r ON r.expense=e.id WHERE e.id=?',
      [id]);
  return rows.firstOrNull;
});
// Convert the stored millisecond timestamp into a date for display and filtering.
DateTime expenseDate(RowData row) =>
    DateTime.fromMillisecondsSinceEpoch(row['occurred'] as int);
// Convert paise into editable rupee text with exactly two fractional digits.
String decimalAmount(int paise) =>
    '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
// Match the title and optional category, then include every time on the selected final
// day.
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
