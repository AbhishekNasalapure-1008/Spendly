// FACULTY EXPLANATION:
// "I calculate the unpaid amount from the loan and its complete repayment history."
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/store.dart';
import '../../core/schema.dart';
export '../../core/schema.dart' show dayKey, fromDay;
import '../personal/ledger.dart';

// A left join includes loans with no payments. Their paid amount starts at zero.
const loanQuery =
    """SELECT l.*, COALESCE(SUM(r.amount),0) AS paid, MIN(r.day) AS first_payment
FROM loans l LEFT JOIN repayments r ON r.loan=l.id""";
// Subtract repayments in paise. A Rs. 2,000 loan with Rs. 750 paid leaves Rs. 1,250.
int outstanding(RowData row) => (row['amount'] as int) - (row['paid'] as int);
// Use closure, remaining money and the due date to label the loan.
String loanStatus(RowData row, int today) {
  if (row['closed'] == 1) return 'Closed';
  if (outstanding(row) == 0) return 'Repaid';
  if ((row['due'] as int) < today) return 'Overdue';
  return row['paid'] == 0 ? 'Open' : 'Partially repaid';
}

// LoanBook checks local loan rules inside SQLite transactions.
class LoanBook {
  LoanBook(this.db);
  final Database db;
  // Return each loan with its payment total, ordered by closure and due date.
  Future<List<RowData>> list() =>
      db.rawQuery('$loanQuery GROUP BY l.id ORDER BY l.closed,l.due,l.id');
  // Read one loan and its latest repayment totals inside the current transaction.
  Future<RowData> _get(Transaction txn, int id) async =>
      (await txn.rawQuery('$loanQuery WHERE l.id=? GROUP BY l.id', [id]))
          .single;
  // Validate dates and amount, then insert or edit without contradicting earlier
  // repayments.
  Future<void> save(RowData values, {int? id}) => db.transaction((txn) async {
        if ((values['person'] as String).trim().isEmpty ||
            (values['amount'] as int) <= 0) {
          throw const FormatException('Enter a name and a positive amount.');
        }
        final start = values['started'] as int;
        if (start > (values['due'] as int)) {
          throw const FormatException(
              'Due date must be on or after the loan date.');
        }
        if (id == null) {
          await txn.insert('loans', values);
          return;
        }
        final old = await _get(txn, id);
        if (old['closed'] == 1) {
          throw const FormatException('This loan is closed.');
        }
        if ((values['amount'] as int) < (old['paid'] as int)) {
          throw const FormatException('Amount cannot be less than repayments.');
        }
        if (old['first_payment'] != null &&
            (start > (old['first_payment'] as int) ||
                values['direction'] != old['direction'])) {
          throw const FormatException(
              'Keep the repayment direction and a loan date before the first repayment.');
        }
        await txn.update('loans', values, where: 'id=?', whereArgs: [id]);
      });
  // Check the date and outstanding balance before adding this repayment to SQLite.
  Future<void> repay(int id, int amount, int day, String notes) =>
      db.transaction((txn) async {
        final loan = await _get(txn, id);
        if (loan['closed'] == 1 || amount <= 0 || amount > outstanding(loan)) {
          throw const FormatException(
              'Repayment must fit the outstanding balance.');
        }
        if (day < (loan['started'] as int) || day > dayKey(DateTime.now())) {
          throw const FormatException(
              'Choose a date between the loan date and today.');
        }
        await txn.insert('repayments',
            {'loan': id, 'amount': amount, 'day': day, 'notes': notes});
      });
  // Close a loan only after repayments have reduced the outstanding amount to zero.
  Future<void> close(int id) => db.transaction((txn) async {
        if (outstanding(await _get(txn, id)) != 0) {
          throw const FormatException(
              'Record the remaining repayment before closing.');
        }
        await txn.update('loans', {'closed': 1},
            where: 'id=?', whereArgs: [id]);
      });
}

// Load the loan list for the dashboard and loan screen.
final loansProvider = FutureProvider((ref) async {
  ref.watch(changes);
  return LoanBook(await ref.watch(databaseProvider.future)).list();
});
// Retrieve the repayment history belonging to one selected loan.
final repaymentsProvider =
    FutureProvider.autoDispose.family<List<RowData>, int>((ref, id) async {
  ref.watch(changes);
  return (await ref.watch(databaseProvider.future)).query('repayments',
      where: 'loan=?', whereArgs: [id], orderBy: 'day DESC,id DESC');
});
// Sum remaining balances for one direction to separate money lent from money borrowed.
int loanTotal(List<RowData> rows, String direction) => rows
    .where((r) => r['direction'] == direction)
    .fold(0, (n, r) => n + outstanding(r));
