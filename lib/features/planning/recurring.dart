// FACULTY EXPLANATION:
// "Students can schedule a repeating payment and separately add a calendar reminder."
import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import '../personal/layout.dart';
import '../personal/ledger.dart';
import 'forms.dart';
import 'loan_book.dart';
import 'schedule_book.dart';

// Read saved schedules for the recurring screen and Home summary.
final schedulesProvider = FutureProvider((ref) async {
  ref.watch(changes);
  return ScheduleBook(await ref.watch(databaseProvider.future)).list();
});
// Turn the next payment date and title into calendar event text for a browser download.
String reminderCalendar(RowData row, DateTime stamp) {
  final day = row['next_day'];
  final summary = (row['title'] as String)
      .replaceAll('\\', r'\\')
      .replaceAll(RegExp(r'[\r\n]+'), r'\n')
      .replaceAll(',', r'\,')
      .replaceAll(';', r'\;');
  final utc = stamp
      .toUtc()
      .toIso8601String()
      .split('.')
      .first
      .replaceAll(RegExp('[-:]'), '');
  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Spendly//Payment reminder//EN',
    'BEGIN:VEVENT',
    'UID:spendly-${row['id']}-$day@local',
    'DTSTAMP:${utc}Z',
    'DTSTART:${day}T090000',
    'DTEND:${day}T091500',
    'SUMMARY:$summary',
    'BEGIN:VALARM',
    'ACTION:DISPLAY',
    'TRIGGER:-P1D',
    'DESCRIPTION:Upcoming payment',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
    ''
  ].join('\r\n');
}

// Save an event file on web or ask Android to open the calendar through a platform
// channel.
Future<void> addReminder(BuildContext context, RowData row) async {
  try {
    if (kIsWeb) {
      final name = 'spendly-${row['id']}-${row['next_day']}.ics';
      await XFile.fromData(
              Uint8List.fromList(
                  utf8.encode(reminderCalendar(row, DateTime.now()))),
              name: name,
              mimeType: 'text/calendar')
          .saveTo(name);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Import the downloaded event into your calendar.')));
      }
    } else {
      final date = fromDay(row['next_day'] as int);
      await const MethodChannel('spendly/calendar').invokeMethod('addEvent', {
        'title': row['title'],
        'begin':
            DateTime(date.year, date.month, date.day, 9).millisecondsSinceEpoch
      });
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not open a calendar reminder on this device.')));
    }
  }
}

// This screen lists schedules and lets the student change their status.
class Recurring extends ConsumerWidget {
  const Recurring({super.key, this.selected = 0});
  final int selected;
  // Tell Riverpod to reload the affected views after schedule changes.
  void refresh(WidgetRef ref) {
    ref.read(changes.notifier).state++;
    ref.invalidate(dashboardProvider);
  }

  // Collect an amount, frequency and start date for a new or existing schedule.
  Future<void> edit(BuildContext context, WidgetRef ref, [RowData? row]) async {
    var title = row?['title'] as String? ?? '',
        category = row?['category'] as String? ?? 'Food',
        frequency = row?['frequency'] as String? ?? 'Monthly';
    var amount = row?['amount'] as int? ?? 0,
        start = row?['start'] as int? ?? dayKey(DateTime.now());
    await showDialog(
        context: context,
        builder: (_) => PlanningForm(
            title: row == null
                ? 'Add recurring expense'
                : 'Edit recurring expense',
            fields: [
              TextFormField(
                  initialValue: title,
                  decoration: const InputDecoration(labelText: 'Payment title'),
                  validator: (s) =>
                      s == null || s.trim().isEmpty ? 'Enter a title' : null,
                  onChanged: (s) => title = s),
              moneyField(row?['amount'] as int?, (v) => amount = v),
              choice('Category', category, categories.keys.toList(),
                  (v) => category = v),
              choice('Frequency', frequency, frequencies, (v) => frequency = v),
              dayField('Start date', start, (v) => start = v),
              Text(row == null
                  ? 'Payments from the start date through today will be added to Transactions.'
                  : 'Changes apply to future payments. Posted expenses keep their original details.')
            ],
            save: () async {
              final book =
                  ScheduleBook(await ref.read(databaseProvider.future));
              await book.save({
                'title': title.trim(),
                'category': category,
                'frequency': frequency,
                'amount': amount,
                'start': start
              }, dayKey(DateTime.now()), id: row?['id'] as int?);
              refresh(ref);
            }));
  }

  // Apply the selected action through ScheduleBook and refresh the displayed schedule.
  Future<void> status(
      BuildContext context, WidgetRef ref, RowData row, String target) async {
    if (target == 'Cancelled') {
      final yes = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
                  title: const Text('Cancel recurring expense?'),
                  content: const Text(
                      'Future payments will stop. Previous expenses stay in Transactions.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('Keep schedule')),
                    FilledButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: const Text('Cancel schedule'))
                  ]));
      if (yes != true || !context.mounted) return;
    }
    try {
      await ScheduleBook(await ref.read(databaseProvider.future))
          .changeStatus(row['id'] as int, target, dayKey(DateTime.now()));
      refresh(ref);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not update schedule. Please retry.')));
      }
    }
  }

  // Show upcoming payments, schedule details and the available control buttons.
  @override
  Widget build(BuildContext context, WidgetRef ref) => PageBody([
        const Heading('Recurring expenses', 'Never miss a regular payment.'),
        ref.watch(schedulesProvider).when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => Retry(() => ref.invalidate(schedulesProvider)),
            data: (rows) {
              final totals = upcoming(rows, DateTime.now());
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InfoCard('${rupees(totals.amount)} upcoming',
                        '${totals.count} payments due this month',
                        dark: true),
                    for (final active in [true, false])
                      if (active ||
                          rows.any((r) => r['status'] != 'Active')) ...[
                        Text(
                            active ? 'Upcoming payments' : 'Inactive schedules',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 10),
                        if (active && !rows.any((r) => r['status'] == 'Active'))
                          const InfoCard('No upcoming payments',
                              'Add a recurring expense to schedule payments.'),
                        for (final row in rows
                            .where((r) => (r['status'] == 'Active') == active))
                          Card(
                              color: Colors.white,
                              elevation: 0,
                              child: ExpansionTile(
                                  key: PageStorageKey('schedule-${row['id']}'),
                                  title: Text(
                                      '${row['title']}   ${rupees(row['amount'] as int)}'),
                                  subtitle: Text(
                                      '${active ? 'Due ${displayDay(context, row['next_day'] as int)}' : row['status']} · ${row['frequency']}'),
                                  children: [
                                    Text(
                                        '${row['category']} · Started ${displayDay(context, row['start'] as int)}'),
                                    if (row['status'] != 'Cancelled')
                                      Wrap(children: [
                                        TextButton(
                                            onPressed: () =>
                                                edit(context, ref, row),
                                            child: const Text('Edit schedule')),
                                        TextButton(
                                            onPressed: () => status(
                                                context,
                                                ref,
                                                row,
                                                active ? 'Paused' : 'Active'),
                                            child: Text(
                                                active ? 'Pause' : 'Resume')),
                                        if (active)
                                          TextButton(
                                              onPressed: () =>
                                                  addReminder(context, row),
                                              child: const Text(
                                                  'Remind me in calendar')),
                                        TextButton(
                                            onPressed: () => status(
                                                context, ref, row, 'Cancelled'),
                                            child:
                                                const Text('Cancel schedule'))
                                      ])
                                  ]))
                      ],
                    FilledButton(
                        onPressed: () => edit(context, ref),
                        child: const Text('Add recurring expense'))
                  ]);
            })
      ],
          appBar: SpendlyAppBar(backFallback: selected == 4 ? '/profile' : '/'),
          footer: FinanceNav(selected));
}
