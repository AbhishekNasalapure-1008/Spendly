import 'dart:math';
import 'package:sqflite/sqflite.dart';
import '../../core/schema.dart';

const frequencies = ['Weekly', 'Monthly', 'Quarterly', 'Yearly'];
int tomorrow(int day) {
  final d = fromDay(day);
  return dayKey(DateTime(d.year, d.month, d.day + 1));
}

/// Calculate each date from the original anchor, never from a clamped February date.
int nextOccurrence(int start, String frequency, int earliest) {
  final anchor = fromDay(start), target = fromDay(earliest);
  if (earliest <= start) return start;
  if (frequency == 'Weekly') {
    final days = DateTime.utc(target.year, target.month, target.day)
        .difference(DateTime.utc(anchor.year, anchor.month, anchor.day))
        .inDays;
    return dayKey(DateTime(
        anchor.year, anchor.month, anchor.day + 7 * ((days + 6) ~/ 7)));
  }
  final stride = switch (frequency) {
    'Monthly' => 1,
    'Quarterly' => 3,
    'Yearly' => 12,
    _ => throw const FormatException('Unknown frequency')
  };
  final months = (target.year - anchor.year) * 12 + target.month - anchor.month;
  int at(int offset) {
    final month = DateTime(anchor.year, anchor.month + offset);
    final last = DateTime(month.year, month.month + 1, 0).day;
    return dayKey(DateTime(month.year, month.month, min(anchor.day, last)));
  }

  final offset = (months ~/ stride) * stride;
  final candidate = at(offset);
  return candidate >= earliest ? candidate : at(offset + stride);
}

class ScheduleBook {
  ScheduleBook(this.db);
  final Database db;
  Future<List<Map<String, Object?>>> list() => db.query('schedules',
      orderBy:
          "CASE status WHEN 'Active' THEN 0 WHEN 'Paused' THEN 1 ELSE 2 END,next_day,id");
  Future<int> catchUp(int today) => db.transaction((txn) => _post(txn, today));
  Future<int> _post(Transaction txn, int today) async {
    final due = await txn.query('schedules',
        where: "status='Active' AND next_day<=?", whereArgs: [today]);
    final batch = txn.batch();
    var processed = 0;
    for (final row in due) {
      var day = row['next_day'] as int;
      while (day <= today) {
        // Both the expense and its durable occurrence marker commit with the cursor.
        batch.rawInsert(
            """INSERT INTO expenses(title,amount,category,occurred) SELECT ?,?,?,?
          WHERE NOT EXISTS (SELECT 1 FROM occurrences WHERE schedule=? AND day=?)""",
            [
              row['title'],
              row['amount'],
              row['category'],
              fromDay(day).millisecondsSinceEpoch,
              row['id'],
              day
            ]);
        batch.rawInsert(
            'INSERT OR IGNORE INTO occurrences(schedule,day) VALUES(?,?)',
            [row['id'], day]);
        day = nextOccurrence(
            row['start'] as int, row['frequency'] as String, tomorrow(day));
        processed++;
      }
      batch.update('schedules', {'next_day': day},
          where: 'id=?', whereArgs: [row['id']]);
    }
    if (due.isNotEmpty) await batch.commit(noResult: true);
    return processed;
  }

  Future<void> save(Map<String, Object?> values, int today, {int? id}) =>
      db.transaction((txn) async {
        if ((values['title'] as String).trim().isEmpty ||
            (values['amount'] as int) <= 0 ||
            !frequencies.contains(values['frequency'])) {
          throw const FormatException(
              'Enter a title, positive amount and frequency.');
        }
        final start = values['start'] as int;
        if (id == null) {
          await txn.insert('schedules', {...values, 'next_day': start});
        } else {
          await _post(txn, today);
          final next =
              nextOccurrence(start, values['frequency'] as String, today);
          final count = await txn.update(
              'schedules', {...values, 'next_day': next},
              where: "id=? AND status!='Cancelled'", whereArgs: [id]);
          if (count != 1) {
            throw const FormatException('This schedule is cancelled.');
          }
        }
        await _post(txn, today);
      });
  Future<void> changeStatus(int id, String target, int today) =>
      db.transaction((txn) async {
        await _post(txn, today);
        final row =
            (await txn.query('schedules', where: 'id=?', whereArgs: [id]))
                .single;
        final old = row['status'];
        if (!((old == 'Active' && target == 'Paused') ||
            (old == 'Paused' && target == 'Active') ||
            (old != 'Cancelled' && target == 'Cancelled'))) {
          throw const FormatException('Schedule status has changed.');
        }
        await txn.update(
            'schedules',
            {
              'status': target,
              if (target == 'Active')
                'next_day': nextOccurrence(
                    row['start'] as int, row['frequency'] as String, today)
            },
            where: 'id=?',
            whereArgs: [id]);
        await _post(txn, today);
      });
}

({int amount, int count}) upcoming(
    List<Map<String, Object?>> rows, DateTime today) {
  final end = dayKey(DateTime(today.year, today.month + 1, 0));
  var count = 0, amount = 0;
  for (final row in rows.where((r) => r['status'] == 'Active')) {
    var day = row['next_day'] as int;
    while (day <= end) {
      count++;
      amount += row['amount'] as int;
      day = nextOccurrence(
          row['start'] as int, row['frequency'] as String, tomorrow(day));
    }
  }
  return (amount: amount, count: count);
}
