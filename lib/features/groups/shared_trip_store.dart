// FACULTY EXPLANATION:
// "I use Supabase to let two devices read the same trip while the server checks
// membership."
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../guest/cloud_account.dart';

// App startup supplies this store only when cloud services initialize.
final sharedTripStore = Provider<SharedTripStore?>((_) => null);
// Observe the active user ID and treat a missing or expired session as signed out.
final sharedUser = StreamProvider.autoDispose<String?>((ref) {
  final auth = ref.watch(cloudAuth);
  if (auth == null) return Stream.value(null);
  return auth.onAuthStateChange.map((event) {
    final session = event.session;
    return session == null || session.isExpired ? null : session.user.id;
  }).distinct();
});

typedef CloudRow = Map<String, dynamic>;

// Keep Supabase queries, remote function calls and receipt transfers in one place.
class SharedTripStore {
  SharedTripStore(this.client);
  final SupabaseClient client;
  static const columns = 'id,name,description,treasurer_id,'
      'members:trip_members(user_id,profile:profiles(display_name))';

  // Without an ID, list visible trips. With an ID, load its roster and invitation metadata
  // for the treasurer.
  Future<List<CloudRow>> read(String? id) async {
    final query = client.from('trips').select(columns);
    if (id == null) return await query.order('created_at', ascending: false);
    final row = await query.eq('id', id).single();
    if (row['treasurer_id'] == client.auth.currentUser?.id) {
      row['invites'] = await client
          .from('trip_invites')
          .select('id,created_at,expires_at,revoked_at')
          .eq('trip_id', id)
          .order('created_at', ascending: false);
    }
    return [row];
  }

  // Ask the server to create a trip and return its ID with the caller as treasurer.
  Future<String> create(
          String name, String description, String displayName) async =>
      await client.rpc<String>('create_shared_trip', params: {
        'p_name': name,
        'p_description': description,
        'p_display_name': displayName,
      });
  // Send the invitation and display name for validation and receive the joined trip ID.
  Future<String> join(String code, String displayName) async =>
      await client.rpc<String>('join_shared_trip', params: {
        'p_code': code,
        'p_display_name': displayName,
      });
  // Ask the server to check the treasurer and update the trip name and description.
  Future<void> edit(String id, String name, String description) async {
    await client.rpc('edit_shared_trip', params: {
      'p_trip': id,
      'p_name': name,
      'p_description': description,
    });
  }

  // Request a new invitation from the server for the selected trip.
  Future<String> issue(String id) async =>
      await client.rpc<String>('issue_trip_invite', params: {'p_trip': id});
  // Revoke the specified invitation so it cannot be used for future joins.
  Future<void> revoke(String id) async {
    await client.rpc('revoke_trip_invite', params: {'p_invite': id});
  }

  // Fetch expenses, contributions, payments, balances and activity in one server snapshot.
  Future<CloudRow> financeSnapshot(String trip) =>
      client.rpc<CloudRow>('shared_finance_snapshot', params: {'p_trip': trip});
  // Send a named financial operation and its arguments to a PostgreSQL function through
  // Supabase.
  Future<dynamic> financeAction(String name, CloudRow params) =>
      client.rpc(name, params: params);
  // Download a private receipt by its trip and expense path.
  Future<Uint8List> receiptBytes(String path) =>
      client.storage.from('shared-trip-receipts').download(path);
  // Upload validated bytes with their image type to the private receipt bucket.
  Future<void> attachReceipt(String path, Uint8List bytes, String type) async {
    await client.storage
        .from('shared-trip-receipts')
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: type));
  }

  // Subscribe to this trip’s activity inserts. Notify the UI to reload on connection or
  // change and remove the channel on cancellation.
  Stream<void> financeChanges(String trip, String uid) {
    final channel = client.channel('finance-$trip-$uid');
    late final StreamController<void> events;
    events = StreamController<void>(onListen: () {
      channel
          .onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: 'shared_activity',
              filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'trip_id',
                  value: trip),
              callback: (_) => events.add(null))
          .subscribe((status, _) {
        if (status == RealtimeSubscribeStatus.subscribed) events.add(null);
        if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut) {
          events.addError(StateError('Live updates unavailable'));
        }
      });
    }, onCancel: () async {
      await client.removeChannel(channel);
    });
    return events.stream;
  }
}
