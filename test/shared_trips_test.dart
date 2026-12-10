import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spendly/features/groups/shared_trip_store.dart';
import 'package:spendly/features/groups/shared_trips.dart';

class TestStore extends Fake implements SharedTripStore {
  bool online = true;
  bool created = false;
  String? joined;
  final code = 'a' * 64;

  @override
  Future<List<CloudRow>> read(String? id) async {
    if (!online) throw StateError('offline');
    if (!created && id == null) return [];
    return [
      {
        'id': 'field-visit',
        'name': 'Field visit',
        'description': '',
        'treasurer_id': 'alice',
        'invites': [],
        'members': [
          {
            'user_id': 'alice',
            'profile': {'display_name': 'Alice'}
          },
          {
            'user_id': 'bob',
            'profile': {'display_name': 'Bob'}
          }
        ],
      }
    ];
  }

  @override
  Future<String> create(
      String name, String description, String displayName) async {
    expect(name, 'Field visit');
    expect(displayName, 'Alice');
    created = true;
    return 'field-visit';
  }

  @override
  Future<String> issue(String id) async => code;
  @override
  Future<String> join(String input, String displayName) async {
    joined = input;
    return 'field-visit';
  }
}

void main() {
  Future<void> mount(WidgetTester t, TestStore store, Stream<String?> users,
      {String path = '/'}) async {
    await t.binding.setSurfaceSize(const Size(420, 1100));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final router = GoRouter(initialLocation: path, routes: [
      GoRoute(path: '/', builder: (_, __) => const SharedTrips()),
      GoRoute(
          path: '/groups/shared/:id',
          builder: (_, s) => SharedTrips(id: s.pathParameters['id'])),
    ]);
    await t.pumpWidget(ProviderScope(overrides: [
      sharedTripStore.overrideWithValue(store),
      sharedUser.overrideWith((_) => users),
    ], child: MaterialApp.router(routerConfig: router)));
    addTearDown(router.dispose);
    await t.pumpAndSettle();
  }

  testWidgets(
      'create opens trip, invite disappears across sign-out and identity change',
      (t) async {
    final store = TestStore();
    final users = StreamController<String?>()..add('alice');
    addTearDown(users.close);
    await mount(t, store, users.stream);
    expect(find.text('You have no shared trips yet.'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Alice');
    await t.tap(find.text('Create shared trip'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(1), 'Field visit');
    await t.tap(find.text('Create trip'));
    await t.pumpAndSettle();
    expect(find.text('Your role: Treasurer'), findsOneWidget);
    await t.tap(find.text('Generate invitation (7 days)'));
    await t.pumpAndSettle();
    expect(find.text(store.code), findsOneWidget);
    users.add(null);
    await t.pumpAndSettle();
    expect(find.text('Sign in to view shared trips'), findsOneWidget);
    expect(find.text(store.code), findsNothing);
    users.add('bob');
    await t.pumpAndSettle();
    expect(find.text('Your role: Member'), findsOneWidget);
    expect(find.text('Generate invitation (7 days)'), findsNothing);
    expect(find.text(store.code), findsNothing);
  });

  testWidgets(
      'refresh after offline error, validate code, join and reopen trip',
      (t) async {
    final store = TestStore()..online = false;
    await mount(t, store, Stream.value('bob'));
    expect(find.textContaining('Could not load shared trips'), findsOneWidget);
    store.online = true;
    await t.tap(find.byTooltip('Refresh shared trips'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Bob');
    await t.tap(find.text('Join shared trip'));
    await t.pumpAndSettle();
    await t.tap(find.text('Join trip'));
    await t.pumpAndSettle();
    expect(store.joined, isNull);
    await t.enterText(find.byType(TextField).last, store.code);
    await t.tap(find.text('Join trip'));
    await t.pumpAndSettle();
    expect(store.joined, store.code);
    expect(find.text('Your role: Member'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await mount(t, store, Stream.value('bob'),
        path: '/groups/shared/field-visit');
    expect(find.text('Field visit'), findsOneWidget);
  });
}
