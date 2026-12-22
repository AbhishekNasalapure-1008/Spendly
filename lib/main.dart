// FACULTY EXPLANATION:
// "I start Flutter here and make cloud services optional so personal finance can work
// offline."
import 'features/groups/trip_screen.dart';
import 'features/groups/settlement_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/guest/profile.dart';
import 'features/groups/groups.dart';
import 'features/groups/shared_trip_store.dart';
import 'features/groups/shared_trips.dart';
import 'features/personal/history.dart';
import 'features/planning/loans.dart';
import 'dart:async';
import 'core/schema.dart';
import 'features/planning/recurring.dart';
import 'features/planning/schedule_book.dart';
import 'features/personal/ledger.dart';
import 'features/personal/expense_form.dart';
import 'features/personal/budgets.dart';
import 'features/personal/details.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthFlowType, FlutterAuthClientOptions, GoTrueClient, Supabase;
import 'features/guest/cloud_account.dart';
import 'core/store.dart';
import 'core/widgets.dart';
import 'features/guest/guest.dart';
import 'features/home/home.dart';

// Prepare platform services before awaiting Supabase. A Future represents a result that
// arrives later.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoRouter.optionURLReflectsImperativeAPIs = true;
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  GoTrueClient? auth;
  SharedTripStore? shared;
  // Only try cloud setup when both build-time values are present.
  if (url.trim().isNotEmpty && key.trim().isNotEmpty) {
    try {
      final sdk = await Supabase.initialize(
        url: url.trim(),
        publishableKey: key.trim(),
        debug: false,
        authOptions: const FlutterAuthClientOptions(
            authFlowType: AuthFlowType.pkce, detectSessionInUri: false),
      );
      auth = sdk.client.auth;
      shared = SharedTripStore(sdk.client);
    } catch (_) {
      debugPrint(
          'Supabase initialization failed. Continuing with local SQLite.');
    }
  }
  // ProviderScope shares the available clients with descendants. runApp mounts the widget
  // tree.
  runApp(ProviderScope(overrides: [
    cloudAuth.overrideWithValue(auth),
    sharedTripStore.overrideWithValue(shared)
  ], child: const Spendly()));
}

// GoRouter maps paths to screens and sends users without a local profile back to
// onboarding.
final router = GoRouter(
    redirect: (context, state) async {
      if (state.uri.path == '/' || state.uri.path == '/setup') return null;
      try {
        final guest = await ProviderScope.containerOf(context, listen: false)
            .read(dashboardProvider.future);
        return guest == null ? '/' : null;
      } catch (_) {
        return '/';
      }
    },
    routes: [
      GoRoute(path: '/', builder: (_, __) => const Entry(), routes: [
        GoRoute(
            path: 'reports',
            builder: (_, s) => ReportsScreen(
                fromProfile: s.uri.queryParameters['from'] == 'profile',
                trip: int.tryParse(s.uri.queryParameters['trip'] ?? ''))),
        GoRoute(path: 'activity', builder: (_, __) => const History()),
        GoRoute(path: 'groups', builder: (_, __) => const Groups(), routes: [
          GoRoute(
              path: 'shared',
              builder: (_, __) => const SharedTrips(),
              routes: [
                GoRoute(
                    path: ':trip',
                    builder: (_, s) =>
                        SharedTrips(id: s.pathParameters['trip'])),
              ]),
          GoRoute(
              path: ':id',
              builder: (_, s) =>
                  TripScreen(int.tryParse(s.pathParameters['id']!) ?? -1),
              routes: [
                GoRoute(
                    path: 'settlements',
                    builder: (_, s) => SettlementScreen(
                        int.tryParse(s.pathParameters['id']!) ?? -1)),
                GoRoute(
                    path: ':section',
                    builder: (_, s) => TripScreen(
                        int.tryParse(s.pathParameters['id']!) ?? -1,
                        section: s.pathParameters['section']!)),
              ])
        ]),
        GoRoute(path: 'profile', builder: (_, __) => const Profile(), routes: [
          GoRoute(path: 'account', builder: (_, __) => const CloudAccount()),
          GoRoute(
              path: 'budget', builder: (_, __) => const Budgets(selected: 4)),
          GoRoute(
              path: 'reminders',
              builder: (_, __) => const Recurring(selected: 4)),
        ])
      ]),
      GoRoute(path: '/expenses/new', builder: (_, __) => const ExpenseForm()),
      GoRoute(
          path: '/expenses/:id',
          builder: (_, s) =>
              ExpensePage(int.tryParse(s.pathParameters['id']!))),
      GoRoute(
          path: '/expenses/:id/edit',
          builder: (_, s) =>
              ExpensePage(int.tryParse(s.pathParameters['id']!), edit: true)),
      GoRoute(path: '/budgets', builder: (_, __) => const Budgets()),
      GoRoute(path: '/loans', builder: (_, __) => const Loans()),
      GoRoute(path: '/recurring', builder: (_, __) => const Recurring()),
      GoRoute(path: '/setup', builder: (_, __) => const Setup()),
    ]);

// The root widget connects app-wide state to Riverpod.
class Spendly extends ConsumerStatefulWidget {
  const Spendly({super.key});
  // Create the State that owns the timer and callback subscription for this app instance.
  @override
  ConsumerState<Spendly> createState() => _SpendlyState();
}

// Keep lifecycle resources alive across rebuilds of the root widget.
class _SpendlyState extends ConsumerState<Spendly> {
  final messenger = GlobalKey<ScaffoldMessengerState>();
  Timer? midnight;
  StreamSubscription<dynamic>? callbacks;
  late final AppLifecycleListener lifecycle;
  // On startup, listen for app resumes and pass Android sign-in codes to Supabase.
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: refreshDay);
    final auth = ref.read(cloudAuth);
    if (auth != null && supportsEmailLinks) {
      callbacks = const EventChannel('spendly/auth_callback')
          .receiveBroadcastStream()
          .asyncMap((code) => exchangeEmailLink(auth, code))
          .listen((error) {
        if (!mounted) return;
        ref.read(linkError.notifier).state = error;
        router.go('/profile/account');
      }, onError: (Object _) {
        if (mounted) ref.read(linkError.notifier).state = invalidLink;
      });
    }
    scheduleMidnight();
  }

  // Schedule a refresh at the next local midnight so a running app notices a new day.
  void scheduleMidnight() {
    midnight?.cancel();
    final now = DateTime.now();
    midnight = Timer(
        DateTime(now.year, now.month, now.day + 1).difference(now), refreshDay);
  }

  // Recheck due schedules and refresh date-sensitive providers when the day changes.
  Future<void> refreshDay() async {
    scheduleMidnight();
    try {
      final db = await ref.read(databaseProvider.future);
      await ScheduleBook(db).catchUp(dayKey(DateTime.now()));
      if (mounted) {
        ref.read(changes.notifier).state++;
        ref.invalidate(dashboardProvider);
      }
    } catch (_) {
      if (mounted) {
        messenger.currentState?.showSnackBar(SnackBar(
            content: const Text('Could not refresh scheduled payments.'),
            action: SnackBarAction(label: 'Retry', onPressed: refreshDay)));
      }
    }
  }

  // Release timers and listeners when Flutter removes the application State.
  @override
  void dispose() {
    callbacks?.cancel();
    lifecycle.dispose();
    midnight?.cancel();
    super.dispose();
  }

  // Build the themed Material app and delegate screen selection to the router.
  @override
  Widget build(BuildContext context) => MaterialApp.router(
      scaffoldMessengerKey: messenger,
      title: 'Spendly',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: ThemeData(
          colorScheme:
              ColorScheme.fromSeed(seedColor: green).copyWith(primary: green),
          scaffoldBackgroundColor: const Color(0xfff6f8f5),
          filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 49),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)))),
          inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none))));
}

// This entry screen waits for the local profile before choosing the first page.
class Entry extends ConsumerWidget {
  const Entry({super.key});
  // Watch the dashboard result and show loading, recovery, Welcome or Home as appropriate.
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(dashboardProvider).when(
          data: (data) => data == null ? const Welcome() : Home(data),
          loading: () => const BrandLoading(),
          error: (_, __) => Scaffold(
              body: Center(
                  child: FilledButton(
                      onPressed: () {
                        ref.invalidate(databaseProvider);
                        ref.invalidate(dashboardProvider);
                      },
                      child:
                          const Text('Could not open local records. Retry')))));
}
