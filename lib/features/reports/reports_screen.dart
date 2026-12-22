// FACULTY EXPLANATION:
// "I select a reporting period or local trip here and use the same figures for charts and
// exports."
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/schema.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import '../personal/layout.dart';
import '../personal/ledger.dart';
import '../groups/trip_book.dart';
import 'report.dart';
import 'report_export.dart';

typedef ReportSelection = ({int start, int end, int? trip});
// Use the selection to load either a personal report or a local trip report.
final reportProvider = FutureProvider.autoDispose
    .family<FinanceReport, ReportSelection>((ref, query) async {
  ref.watch(changes);
  ref.watch(tripRevision);
  final book = ReportBook(await ref.watch(databaseProvider.future));
  return query.trip == null
      ? book.personal(fromDay(query.start), fromDay(query.end))
      : book.group(query.trip!);
});

// This screen accepts an optional trip and remembers how it was opened.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key, this.trip, this.fromProfile = false});
  final bool fromProfile;
  final int? trip;
  // Create the State that tracks the reporting period and export progress.
  @override
  ConsumerState<ReportsScreen> createState() => _ReportsState();
}

// Keep the selection and export controls available across rebuilds.
class _ReportsState extends ConsumerState<ReportsScreen> {
  late final now = DateTime.now();
  late DateTime start = DateTime(now.year, now.month),
      end = DateTime(now.year, now.month + 1, 0);
  late int? trip = widget.trip;
  bool exporting = false;
  String range = 'This month';

  // Apply a preset period or ask the user to choose a custom range.
  Future<void> selectRange(String? value) async {
    if (value == null) return;
    if (value == 'Custom range') {
      final dates = await showDateRangePicker(
          context: context,
          firstDate: DateTime(1900),
          lastDate: DateTime(2200),
          initialDateRange: DateTimeRange(start: start, end: end));
      if (dates == null || !mounted) return;
      setState(() {
        range = value;
        start = dates.start;
        end = dates.end;
      });
      return;
    }
    setState(() {
      range = value;
      final offset = value == 'Last month' ? 1 : 0;
      start = DateTime(
          now.year, now.month - (value == 'Last six months' ? 5 : offset));
      end = DateTime(now.year, now.month + 1 - offset, 0);
    });
  }

  // Send the loaded report to export or sharing and report any failure to the student.
  Future<void> deliver(FinanceReport report, String format) async {
    setState(() => exporting = true);
    try {
      if (format == 'summary') {
        await shareSummary(report);
      } else {
        await exportReport(report, format);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(kIsWeb
                ? (format == 'summary'
                    ? 'Trip summary copied'
                    : 'Download requested')
                : 'Share sheet opened')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not export the report. Please retry.')));
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  // Display selection controls and handle the loading, error and report states.
  @override
  Widget build(BuildContext context) {
    final selection = (start: dayKey(start), end: dayKey(end), trip: trip);
    final result = ref.watch(reportProvider(selection));
    return PageBody([
      const Heading('Reports & insights', 'Understand where your money goes.'),
      ref.watch(tripList).when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => Retry(() => ref.invalidate(tripList)),
          data: (trips) => DropdownButtonFormField<int>(
              isExpanded: true,
              value: trip == null
                  ? 0
                  : trips.any((t) => t['id'] == trip)
                      ? trip
                      : null,
              decoration: const InputDecoration(labelText: 'Report'),
              items: [
                const DropdownMenuItem(
                    value: 0, child: Text('Personal finances')),
                for (final t in trips)
                  DropdownMenuItem(
                      value: t['id'] as int,
                      child: Text(t['name'] as String,
                          overflow: TextOverflow.ellipsis))
              ],
              onChanged: (id) => setState(() => trip = id == 0 ? null : id))),
      if (trip == null)
        DropdownButtonFormField<String>(
            value: range,
            decoration: const InputDecoration(labelText: 'Date range'),
            items: [
              for (final label in [
                'This month',
                'Last month',
                'Last six months',
                'Custom range'
              ])
                DropdownMenuItem(value: label, child: Text(label))
            ],
            onChanged: selectRange),
      const SizedBox(height: 16),
      result.when(
          skipLoadingOnRefresh: false,
          loading: () => const LinearProgressIndicator(),
          error: (_, __) =>
              Retry(() => ref.invalidate(reportProvider(selection))),
          data: (report) =>
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (trip == null) ...personal(report) else ...group(report),
                const SizedBox(height: 16),
                const Text('Export report',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text(trip == null
                    ? 'Includes transaction titles and your guest name.'
                    : 'Includes member names, allocations and payments. Receipts and notes stay on this device.'),
                Wrap(spacing: 8, children: [
                  for (final format in ['pdf', 'csv'])
                    OutlinedButton.icon(
                        onPressed:
                            exporting ? null : () => deliver(report, format),
                        icon: const Icon(Icons.file_download_outlined),
                        label: Text('Export ${format.toUpperCase()}')),
                  if (trip != null)
                    TextButton(
                        onPressed:
                            exporting ? null : () => deliver(report, 'summary'),
                        child: Text(kIsWeb
                            ? 'Copy trip summary'
                            : 'Share trip summary'))
                ])
              ]))
    ],
        appBar: const SpendlyAppBar(backFallback: '/'),
        footer: FinanceNav(widget.trip != null
            ? 3
            : widget.fromProfile
                ? 4
                : 0));
  }

  // Turn a personal report into summary cards and spending comparisons.
  List<Widget> personal(FinanceReport r) {
    final total = r.section('Summary').single.amount,
        ranked = r.section('Categories').toList();
    final limits = r.section('Monthly budget').toList(),
        actual = r.section('Budget actual in range').toList();
    return [
      InfoCard('Spending · ${rupees(total)}', r.period, dark: true),
      if (ranked.isEmpty)
        const Text('No expenses in this date range.')
      else
        InfoCard('Highest spending category',
            '${ranked.first.label} · ${rupees(ranked.first.amount)}'),
      _Chart('Monthly spending', r.section('Monthly trend').toList()),
      if (ranked.isNotEmpty)
        _Chart('Category distribution', ranked, scale: total),
      const SizedBox(height: 12),
      const Text('Budget utilization',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      if (limits.isEmpty) const Text('No budgets set for these months.'),
      for (var i = 0; i < limits.length; i++)
        ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${limits[i].label} · ${limits[i].category}'),
            subtitle: Text(
                '${rupees(actual[i].amount)} in range / ${rupees(limits[i].amount)} monthly limit'),
            trailing: Text(actual[i].amount > limits[i].amount
                ? 'Over budget'
                : limits[i].amount == 0
                    ? 'Zero limit'
                    : '${(actual[i].amount * 100 ~/ limits[i].amount)}%')),
      for (final l in r.section('Current loans'))
        InfoCard(l.label, rupees(l.amount)),
      const Text('Next scheduled payments',
          style: TextStyle(fontWeight: FontWeight.bold)),
      if (r.section('Scheduled next payments').isEmpty)
        const Text('No upcoming recurring payments.'),
      for (final l in r.section('Scheduled next payments'))
        ListTile(
            title: Text(l.label),
            subtitle: Text(l.date),
            trailing: Text(rupees(l.amount)))
    ];
  }

  // Present the local trip report and expandable financial details.
  List<Widget> group(FinanceReport r) => [
        InfoCard(r.subject, r.period, dark: true),
        for (final l in r.section('Trip overview'))
          ListTile(title: Text(l.label), trailing: Text(rupees(l.amount))),
        for (final section in [
          'Member contributions',
          'Member shares',
          'Member balances',
          'Outstanding payments',
          'Completed peer payments',
          'Pool refunds'
        ])
          ExpansionTile(title: Text(section), children: [
            if (r.section(section).isEmpty)
              const ListTile(title: Text('No records yet.')),
            for (final l in r.section(section))
              ListTile(
                  title: Text(l.label),
                  subtitle: Text(l.context),
                  trailing: Text(rupees(l.amount)))
          ])
      ];
}

// Compare labelled report amounts using horizontal bars.
class _Chart extends StatelessWidget {
  const _Chart(this.title, this.rows, {this.scale});
  final String title;
  final List<ReportLine> rows;
  final int? scale;
  // Scale the bars against a common reference so their lengths can be compared.
  @override
  Widget build(BuildContext context) {
    final max =
        scale ?? rows.fold<int>(0, (v, l) => v > l.amount ? v : l.amount);
    return Card(
        color: Colors.white,
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold)),
                  for (final l in rows)
                    Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${l.label} · ${rupees(l.amount)}'),
                              LinearProgressIndicator(
                                  value: max == 0 ? 0 : l.amount / max,
                                  color: green,
                                  backgroundColor: const Color(0xffe5ece8),
                                  semanticsLabel: l.label,
                                  semanticsValue: rupees(l.amount))
                            ]))
                ])));
  }
}
