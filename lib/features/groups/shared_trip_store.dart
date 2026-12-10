import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../guest/cloud_account.dart';

final sharedTripStore = Provider<SharedTripStore?>((_) => null);
final sharedUser = StreamProvider.autoDispose<String?>((ref) {
  final auth = ref.watch(cloudAuth);
  if (auth == null) return Stream.value(null);
  return auth.onAuthStateChange.map((event) {
    final session = event.session;
    return session == null || session.isExpired ? null : session.user.id;
  }).distinct();
});

typedef CloudRow = Map<String, dynamic>;

class SharedTripStore {
  SharedTripStore(this.client);
  final SupabaseClient client;
  static const columns = 'id,name,description,treasurer_id,'
      'members:trip_members(user_id,profile:profiles(display_name))';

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

  Future<String> create(
          String name, String description, String displayName) async =>
      await client.rpc<String>('create_shared_trip', params: {
        'p_name': name,
        'p_description': description,
        'p_display_name': displayName,
      });
  Future<String> join(String code, String displayName) async =>
      await client.rpc<String>('join_shared_trip', params: {
        'p_code': code,
        'p_display_name': displayName,
      });
  Future<void> edit(String id, String name, String description) async {
    await client.rpc('edit_shared_trip', params: {
      'p_trip': id,
      'p_name': name,
      'p_description': description,
    });
  }

  Future<String> issue(String id) async =>
      await client.rpc<String>('issue_trip_invite', params: {'p_trip': id});
  Future<void> revoke(String id) async {
    await client.rpc('revoke_trip_invite', params: {'p_invite': id});
  }

  Future<CloudRow> financeSnapshot(String trip) =>
      client.rpc<CloudRow>('shared_finance_snapshot', params: {'p_trip': trip});
  Future<dynamic> financeAction(String name, CloudRow params) =>
      client.rpc(name, params: params);
  Future<Uint8List> receiptBytes(String path) =>
      client.storage.from('shared-trip-receipts').download(path);
  Future<void> attachReceipt(String path, Uint8List bytes, String type) async {
    await client.storage
        .from('shared-trip-receipts')
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: type));
  }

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
