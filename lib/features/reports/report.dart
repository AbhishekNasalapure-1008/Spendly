// FACULTY EXPLANATION:
// "I use the same report rows for the on-screen summaries and the exported files."
import 'package:sqflite/sqflite.dart';
import '../../core/schema.dart';
import '../personal/ledger.dart';
import '../planning/loan_book.dart';
import '../groups/trip_book.dart';
import '../groups/settlement_book.dart';

// Keep the calendar date portion of the ISO timestamp.
String isoDay(DateTime d) => d.toIso8601String().substring(0, 10);
// Convert a numeric month key to a readable year and month.
String monthLabel(int m) =>
    '${m ~/ 100}-${(m % 100).toString().padLeft(2, '0')}';

// A report line carries one amount in paise with optional transaction details.
/// A report row has one amount, in paise. Section totals are explicit.
class ReportLine {
  const ReportLine(this.section, this.label, this.amount,
      {this.date = '',
      this.category = '',
      this.payment = '',
      this.member = ''});
  final String section, label, date, category, payment, member;
  final int amount;
  // Combine only the populated details for this row’s subtitle.
  String get context =>
      [date, category, payment, member].where((s) => s.isNotEmpty).join(' · ');
}

// Package the report title, period, filename and rows for display or export.
class FinanceReport {
  FinanceReport(
      this.title, this.subject, this.period, this.filename, this.lines);
  final String title, subject, period, filename;
  final List<ReportLine> lines;
  // Return the rows belonging to one named report section.
  Iterable<ReportLine> section(String name) =>
      lines.where((line) => line.section == name);
}

// ReportBook reads local SQLite data for personal and group reports.
class ReportBook {
  ReportBook(this.db);
  final Database db;

  // Assemble personal finance totals and breakdowns for the selected date range in one
  // transaction.
  Future<FinanceReport> personal(DateTime start, DateTime end) =>
      db.transaction((tx) async {
        final from = DateTime(start.year, start.month, start.day);
        final until = DateTime(end.year, end.month, end.day + 1);
        if (!from.isBefore(until)) throw ArgumentError('Invalid date range');
        final rows = await tx.query('expenses',
            columns: ['title', 'category', 'payment', 'amount', 'occurred'],
            where: 'occurred>=? AND occurred<?',
            whereArgs: [
              from.millisecondsSinceEpoch,
              until.millisecondsSinceEpoch
            ],
            orderBy: 'occurred,id');
        final categories = <String, int>{},
            months = <int, int>{},
            byMonthCategory = <(int, String), int>{};
        for (var d = DateTime(from.year, from.month);
            d.isBefore(until);
            d = DateTime(d.year, d.month + 1)) {
          months[monthKey(d)] = 0;
        }
        final items = <ReportLine>[];
        var total = 0;
        for (final r in rows) {
          final amount = r['amount'] as int,
              category = r['category'] as String,
              date = expenseDate(r),
              month = monthKey(date);
          total += amount;
          months[month] = months[month]! + amount;
          categories.update(category, (n) => n + amount,
              ifAbsent: () => amount);
          byMonthCategory.update((month, category), (n) => n + amount,
              ifAbsent: () => amount);
          items.add(ReportLine('Transactions', r['title'] as String, amount,
              date: isoDay(date),
              category: category,
              payment: r['payment'] as String));
        }
        final ranked = categories.entries.toList()
          ..sort((a, b) => a.value == b.value
              ? a.key.compareTo(b.key)
              : b.value.compareTo(a.value));
        final budgets = await tx.query('budgets',
            where: 'month BETWEEN ? AND ?',
            whereArgs: [monthKey(from), monthKey(end)],
            orderBy: 'month,category');
        final loans = await tx.rawQuery('$loanQuery GROUP BY l.id');
        final schedules = await tx.query('schedules',
            columns: ['title', 'amount', 'next_day'],
            where: "status='Active'",
            orderBy: 'next_day,id');
        final guest = (await tx.query('profile', columns: ['name']))
                .firstOrNull?['name'] as String? ??
            'Guest';
        final lines = [
          ReportLine('Summary', 'Total spending', total),
          for (final e in ranked) ReportLine('Categories', e.key, e.value),
          for (final e in months.entries)
            ReportLine('Monthly trend', monthLabel(e.key), e.value),
          for (final b in budgets) ...[
            ReportLine('Monthly budget', monthLabel(b['month'] as int),
                b['amount'] as int,
                category:
                    b['category'] == '' ? 'Overall' : b['category'] as String),
            ReportLine(
                'Budget actual in range',
                monthLabel(b['month'] as int),
                b['category'] == ''
                    ? months[b['month']]!
                    : byMonthCategory[(
                          b['month'] as int,
                          b['category'] as String
                        )] ??
                        0,
                category:
                    b['category'] == '' ? 'Overall' : b['category'] as String),
          ],
          ReportLine('Current loans', 'Outstanding borrowed',
              loanTotal(loans, 'Borrowed')),
          ReportLine(
              'Current loans', 'Outstanding lent', loanTotal(loans, 'Lent')),
          for (final r in schedules)
            ReportLine('Scheduled next payments', r['title'] as String,
                r['amount'] as int,
                date: isoDay(fromDay(r['next_day'] as int))),
          ...items
        ];
        return FinanceReport(
            'Personal expense report',
            guest,
            '${isoDay(from)} to ${isoDay(end)}',
            'spendly-personal-${isoDay(from)}-${isoDay(end)}',
            lines);
      });

  // Reuse the local settlement calculation to keep group shares and balances consistent
  // with the trip screen.
  Future<FinanceReport> group(int id) => db.transaction((tx) async {
        final trip =
            (await tx.rawQuery('$tripSummary WHERE t.id=?', [id])).single;
        final state = await SettlementBook(db).readInTransaction(tx, id);
        final names = {for (final b in state.balances) b.id: b.name};
        final lines = <ReportLine>[
          ReportLine(
              'Trip overview', 'Approved spending', trip['spent'] as int),
          ReportLine('Trip overview', 'Personal-funded spending',
              (trip['spent'] as int) - (trip['pooled'] as int)),
          ReportLine(
              'Trip overview', 'Pool-funded spending', trip['pooled'] as int),
          ReportLine(
              'Trip overview', 'Total contributions', trip['collected'] as int),
          ReportLine('Trip overview', 'Available pool', state.poolBalance),
          for (final b in state.balances) ...[
            ReportLine('Member contributions', b.name, b.contributed),
            ReportLine('Member shares', b.name, b.fairShare),
            ReportLine('Member balances', b.name, b.netBalance,
                category: b.active ? 'Member' : 'Removed member'),
          ],
          for (final s in state.suggestions)
            ReportLine('Outstanding payments', '${s.fromName} → ${s.toName}',
                s.amount),
          for (final r in state.records)
            ReportLine(
                r['payer'] == null ? 'Pool refunds' : 'Completed peer payments',
                "${r['payer_name']} → ${r['payee_name']}",
                r['amount'] as int,
                date: isoDay(fromDay(r['day'] as int))),
        ];
        for (final c in await tx.query('contributions',
            columns: ['member', 'amount', 'day'],
            where: 'trip=?',
            whereArgs: [id],
            orderBy: 'day,id')) {
          lines.add(ReportLine(
              'Contribution history', names[c['member']]!, c['amount'] as int,
              date: isoDay(fromDay(c['day'] as int))));
        }
        for (final e in await tx.query('trip_expenses',
            columns: [
              'title',
              'payer',
              'amount',
              'day',
              'source',
              'category',
              'participants',
              'split_type',
              'split_data'
            ],
            where: "trip=? AND status='Approved'",
            whereArgs: [id],
            orderBy: 'day,id')) {
          final title = e['title'] as String,
              amount = e['amount'] as int,
              date = isoDay(fromDay(e['day'] as int));
          lines.add(ReportLine('Approved expenses', title, amount,
              date: date,
              category: e['category'] as String,
              payment: e['source'] as String,
              member: names[e['payer']]!));
          final shares = computeShares(
              amount,
              e['split_type'] as String,
              e['split_data'] as String,
              parseParticipants(e['participants'] as String));
          for (final s in shares.entries) {
            lines.add(ReportLine('Expense allocations', title, s.value,
                date: date, member: names[s.key]!));
          }
        }
        return FinanceReport(
            'Group trip report',
            trip['name'] as String,
            '${isoDay(fromDay(trip['start'] as int))} to ${isoDay(fromDay(trip['end'] as int))}',
            'spendly-trip-$id-${trip['start']}',
            lines);
      });
}
