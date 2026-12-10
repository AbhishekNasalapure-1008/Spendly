import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/schema.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import '../personal/layout.dart';
import '../personal/ledger.dart';
import '../planning/forms.dart';
import 'trip_book.dart';

Widget tripText(String label, String initial, ValueChanged<String> change,
        {bool required = false}) =>
    TextFormField(
        initialValue: initial,
        decoration: InputDecoration(labelText: label),
        onChanged: change,
        validator: (v) => required && (v == null || v.trim().isEmpty)
            ? 'Enter $label'
            : null);
Future<void> editTrip(BuildContext context, WidgetRef ref,
    [RowData? trip]) async {
  var name = trip?['name'] as String? ?? '',
      description = trip?['description'] as String? ?? '',
      status = trip?['status'] as String? ?? 'Active';
  var start = trip?['start'] as int? ?? dayKey(DateTime.now()),
      end = trip?['end'] as int? ?? start;
  int? created;
  await showDialog(
      context: context,
      builder: (_) => PlanningForm(
          title: trip == null ? 'New trip' : 'Edit trip',
          fields: [
            tripText('Trip name', name, (v) => name = v, required: true),
            tripText('Description', description, (v) => description = v),
            dayField('Start date', start, (v) => start = v),
            dayField('End date', end, (v) => end = v),
            if (trip != null)
              choice('Trip status', status, ['Active', 'Completed', 'Archived'],
                  (v) => status = v)
          ],
          save: () async {
            final book = TripBook(await ref.read(databaseProvider.future));
            if (trip == null) {
              created = await book.create(name, description, start, end);
            } else {
              await book.edit(
                  trip['id'] as int, name, description, start, end, status);
            }
            ref.read(tripRevision.notifier).state++;
          }));
  if (created != null && context.mounted) context.push('/groups/$created');
}

class Groups extends ConsumerStatefulWidget {
  const Groups({super.key});
  @override
  ConsumerState<Groups> createState() => _GroupsState();
}

class _GroupsState extends ConsumerState<Groups> {
  String status = 'All';
  @override
  Widget build(BuildContext context) => PageBody([
        const Heading('Group trips', 'Shared spending, clear settlements'),
        ListTile(
            title: const Text('My shared trips'),
            subtitle: const Text('Cloud trips · Internet required'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/groups/shared')),
        ref.watch(tripList).when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => Retry(() => ref.invalidate(tripList)),
            data: (rows) {
              final active =
                  rows.where((r) => r['status'] == 'Active').firstOrNull;
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (active != null)
                      InkWell(
                          onTap: () => context.push('/groups/${active['id']}'),
                          child: InfoCard(active['name'] as String,
                              'Active trip · ${rupees(balance(active))} available',
                              dark: true)),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Local trips'),
                          TextButton.icon(
                              onPressed: () => editTrip(context, ref),
                              icon: const Icon(Icons.add),
                              label: const Text('New trip'))
                        ]),
                    choice(
                        'Show trips',
                        status,
                        ['All', 'Active', 'Completed', 'Archived'],
                        (v) => setState(() => status = v)),
                    for (final r in rows
                        .where((r) => status == 'All' || r['status'] == status))
                      Card(
                          color: Colors.white,
                          child: ListTile(
                              title: Text(r['name'] as String),
                              subtitle: Text(
                                  "${r['status']} · ${r['people']} members · Treasurer: ${r['keeper']}\n${rupees(balance(r))} available"),
                              onTap: () => context.push('/groups/${r['id']}'))),
                    if (!rows
                        .any((r) => status == 'All' || r['status'] == status))
                      const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No trips in this view.'))
                  ]);
            })
      ], footer: const FinanceNav(3));
}
