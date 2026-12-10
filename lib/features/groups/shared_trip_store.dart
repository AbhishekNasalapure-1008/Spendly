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
}
