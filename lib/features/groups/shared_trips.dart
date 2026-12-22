// FACULTY EXPLANATION:
// "A student can create a shared trip or join one using an invitation and a signed-in
// identity."
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/widgets.dart';
import '../personal/layout.dart';
import 'shared_trip_store.dart';
import 'shared_finance.dart';

// The optional trip ID selects the list or a single shared trip.
class SharedTrips extends ConsumerWidget {
  const SharedTrips({super.key, this.id});
  final String? id;

  // Watch the session and switch between sign-in guidance and the current user’s trip
  // content.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(sharedTripStore);
    final identity = ref.watch(sharedUser);
    return PageBody([
      Heading(id == null ? 'My shared trips' : 'Shared trip details',
          'Cloud trips require an internet connection.'),
      if (store == null)
        const Text('Cloud sharing is unavailable in this build.')
      else
        identity.when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => TextButton(
            onPressed: () => ref.invalidate(sharedUser),
            child: const Text('Retry cloud session'),
          ),
          data: (uid) => uid == null
              ? FilledButton(
                  onPressed: () => context.push('/profile/account'),
                  child: const Text('Sign in to view shared trips'))
              : _TripContent(
                  key: ValueKey((uid, id)), store: store, uid: uid, id: id),
        ),
    ],
        appBar: SpendlyAppBar(
            backFallback: id == null ? '/groups' : '/groups/shared'),
        footer: const FinanceNav(3));
  }
}

// Bind this view to a particular account, store and optional trip.
class _TripContent extends StatefulWidget {
  const _TripContent(
      {super.key, required this.store, required this.uid, this.id});
  final SharedTripStore store;
  final String uid;
  final String? id;
  // Create an independent State for the selected account and trip.
  @override
  State<_TripContent> createState() => _TripContentState();
}

// Keep the current query, input controllers and newly issued invitation on this screen.
class _TripContentState extends State<_TripContent> {
  late Future<List<CloudRow>> rows = widget.store.read(widget.id);
  final name = TextEditingController();
  final description = TextEditingController();
  final displayName = TextEditingController();
  final invite = TextEditingController();
  String? newCode, error;
  bool busy = false;

  // Release the input controllers when the user leaves or changes account.
  @override
  void dispose() {
    for (final c in [name, description, displayName, invite]) {
      c.dispose();
    }
    super.dispose();
  }

  // Replace the pending query so the screen requests fresh cloud data.
  void refresh() => setState(() {
        rows = widget.store.read(widget.id);
      });

  // Navigate to a shared trip by ID and reload the list on return.
  Future<void> open(String id) async {
    await context.push('/groups/shared/${Uri.encodeComponent(id)}');
    if (mounted) refresh();
  }

  // Prevent overlapping actions and show feedback if a cloud request fails.
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on PostgrestException catch (e) {
      if (mounted) {
        error = switch (e.code) {
          '22023' => 'Invalid, expired or revoked invitation.',
          '42501' => 'Your account cannot perform this action.',
          'PGRST202' =>
            'Shared trip services are unavailable. Check the database deployment.',
          _ =>
            'Could not complete the request. Refresh and check the trip before retrying.',
        };
      }
    } catch (_) {
      if (mounted) {
        error =
            'Request failed. Check your connection, then refresh before retrying.';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // Validate the display name and trip inputs, call create or join, then open the returned
  // trip.
  Future<void> enterTrip(bool joining) async {
    if (displayName.text.trim().isEmpty ||
        (joining
            ? !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(invite.text.trim())
            : name.text.trim().isEmpty)) {
      setState(() => error = joining
          ? 'Enter your display name and the full invitation code.'
          : 'Enter a trip name and your display name.');
      return;
    }
    final id = joining
        ? await widget.store.join(invite.text.trim(), displayName.text.trim())
        : await widget.store.create(
            name.text.trim(), description.text.trim(), displayName.text.trim());
    if (!mounted) return;
    invite.clear();
    name.clear();
    description.clear();
    await open(id);
  }

  // Bind a labelled text field to its controller and enforce the length limit.
  Widget field(TextEditingController c, String label, int limit) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
          controller: c,
          autocorrect: c != invite,
          enableSuggestions: c != invite,
          enabled: !busy,
          maxLength: limit,
          decoration: InputDecoration(labelText: label, counterText: '')));

  // Read the display name nested inside the member’s profile.
  String memberName(CloudRow row) => row['profile']['display_name'] as String;
  // Extract the roster from the Supabase trip result.
  List<CloudRow> members(CloudRow trip) =>
      (trip['members'] as List).cast<CloudRow>();

  // Present visible trips with separate create and join forms.
  List<Widget> list(List<CloudRow> trips) => [
        if (trips.isEmpty) const Text('You have no shared trips yet.'),
        for (final trip in trips)
          ListTile(
              title: Text(trip['name']),
              trailing: const Icon(Icons.chevron_right),
              subtitle: Text(
                  '${members(trip).length} members · Treasurer: ${memberName(members(trip).firstWhere((m) => m['user_id'] == trip['treasurer_id']))}'),
              onTap: busy ? null : () => open(trip['id'])),
        const SizedBox(height: 16),
        field(displayName, 'Your cloud display name (first trip)', 80),
        ExpansionTile(title: const Text('Create shared trip'), children: [
          field(name, 'Trip name', 120),
          field(description, 'Description', 1000),
          FilledButton(
              onPressed: busy ? null : () => run(() => enterTrip(false)),
              child: const Text('Create trip')),
        ]),
        ExpansionTile(title: const Text('Join shared trip'), children: [
          field(invite, 'Invitation code', 64),
          FilledButton(
              onPressed: busy ? null : () => run(() => enterTrip(true)),
              child: const Text('Join trip')),
        ]),
      ];

  // Ask for revised details, save them through the store and refresh the trip.
  Future<void> edit(CloudRow trip) async {
    name.text = trip['name'];
    description.text = trip['description'];
    final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Edit shared trip'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: name,
                      maxLength: 120,
                      decoration:
                          const InputDecoration(labelText: 'Trip name')),
                  TextField(
                      controller: description,
                      maxLength: 1000,
                      decoration:
                          const InputDecoration(labelText: 'Description')),
                ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Save'))
                ]));
    if (!mounted || save != true) return;
    if (name.text.trim().isEmpty) {
      setState(() => error = 'Enter a trip name.');
      return;
    }
    await widget.store
        .edit(widget.id!, name.text.trim(), description.text.trim());
    if (mounted) refresh();
  }

  // Render the roster and finance dashboard. The treasurer also sees invitation controls.
  List<Widget> detail(CloudRow trip) {
    final keeper = trip['treasurer_id'];
    return [
      InfoCard(trip['name'], trip['description'], dark: true),
      Text(keeper == widget.uid ? 'Your role: Treasurer' : 'Your role: Member'),
      ExpansionTile(title: const Text('Shared trip dashboard'), children: [
        Builder(
            builder: (_) =>
                SharedFinance(store: widget.store, trip: trip, uid: widget.uid))
      ]),
      for (final m in members(trip))
        ListTile(
            title: Text(memberName(m)),
            subtitle: Text(m['user_id']),
            trailing: m['user_id'] == keeper
                ? const Tooltip(message: 'Treasurer', child: Icon(Icons.star))
                : null),
      if (keeper == widget.uid) ...[
        TextButton(
            onPressed: busy ? null : () => run(() => edit(trip)),
            child: const Text('Edit trip settings')),
        FilledButton(
            onPressed: busy
                ? null
                : () => run(() async {
                      final value = await widget.store.issue(widget.id!);
                      if (mounted) {
                        newCode = value;
                        refresh();
                      }
                    }),
            child: const Text('Generate invitation (7 days)')),
        if (newCode != null) ...[
          const Text(
              'Anyone with this code can join until it expires or is revoked. Copy it before leaving this screen.'),
          SelectableText(newCode!),
          Wrap(children: [
            TextButton(
                onPressed: busy
                    ? null
                    : () => run(
                        () => Clipboard.setData(ClipboardData(text: newCode!))),
                child: const Text('Copy code')),
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
              TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() => const MethodChannel('spendly/reports')
                          .invokeMethod<void>('shareText',
                              'Join my SPENDLY trip. Open Groups → My shared trips → Join shared trip and enter this code:\n$newCode')),
                  child: const Text('Share invitation')),
          ]),
        ],
        for (final item in (trip['invites'] as List? ?? []))
          ListTile(
              title: Text(
                  'Invitation · ${(item['id'] as String).substring(0, 8)}'),
              subtitle: Text(item['revoked_at'] == null
                  ? 'Expires ${DateTime.parse(item['expires_at']).toLocal()}'
                  : 'Revoked'),
              trailing: item['revoked_at'] != null ||
                      DateTime.parse(item['expires_at'])
                          .isBefore(DateTime.now())
                  ? null
                  : TextButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                                await widget.store.revoke(item['id']);
                                if (mounted) {
                                  newCode = null;
                                  refresh();
                                }
                              }),
                      child: const Text('Revoke'))),
      ],
    ];
  }

  // Handle loading, errors and the result of the active trip query.
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(
            alignment: Alignment.centerRight,
            child: IconButton(
                tooltip: 'Refresh shared trips',
                onPressed: busy ? null : refresh,
                icon: const Icon(Icons.refresh))),
        if (busy) const LinearProgressIndicator(),
        if (error != null) Semantics(liveRegion: true, child: Text(error!)),
        FutureBuilder<List<CloudRow>>(
            future: rows,
            builder: (_, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return const Text(
                    'Could not load shared trips. Check your connection and membership, then refresh.');
              }
              final result = snapshot.requireData;
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children:
                      widget.id == null ? list(result) : detail(result.single));
            }),
      ]);
}
