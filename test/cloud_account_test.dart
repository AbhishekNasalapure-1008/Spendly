import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendly/features/guest/cloud_account.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeAuth extends Fake implements GoTrueClient {
  final events = StreamController<AuthState>.broadcast();
  final signedIn = Session(
      accessToken: '',
      tokenType: 'bearer',
      user: const User(
          id: 'test-cloud-id',
          email: 'guest@example.test',
          aud: 'authenticated',
          createdAt: '',
          appMetadata: {},
          userMetadata: {}));
  @override
  Session? currentSession;
  @override
  Stream<AuthState> get onAuthStateChange => events.stream;
  int sends = 0;
  Object? sendError;
  Completer<void>? pending;

  @override
  Future<void> signInWithOtp(
      {String? email,
      String? phone,
      String? emailRedirectTo,
      bool? shouldCreateUser,
      Map<String, dynamic>? data,
      String? captchaToken,
      OtpChannel channel = OtpChannel.sms}) async {
    expect(email, 'guest@example.test');
    sends++;
    if (sendError != null) throw sendError!;
    await pending?.future;
  }

  @override
  Future<AuthResponse> verifyOTP(
      {String? email,
      String? phone,
      String? token,
      required OtpType type,
      String? redirectTo,
      String? captchaToken,
      String? tokenHash}) async {
    expect(type, OtpType.email);
    expect(email, 'guest@example.test');
    if (token != '123456') {
      throw const AuthException('expired', code: 'otp_expired');
    }
    currentSession = signedIn;
    events.add(AuthState(AuthChangeEvent.signedIn, currentSession));
    return AuthResponse(session: currentSession);
  }

  @override
  Future<void> signOut({SignOutScope scope = SignOutScope.local}) async {
    expect(scope, SignOutScope.local);
    currentSession = null;
    events.add(const AuthState(AuthChangeEvent.signedOut, null));
  }
}

void main() {
  Future<void> open(WidgetTester t, FakeAuth? auth) async {
    await t.pumpWidget(ProviderScope(
        overrides: [cloudAuth.overrideWithValue(auth)],
        child: const MaterialApp(home: CloudAccount())));
    await t.pumpAndSettle();
    if (auth != null) addTearDown(auth.events.close);
  }

  testWidgets('offline builds retain guest access', (t) async {
    await open(t, null);
    expect(find.textContaining('Guest mode is ready'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets(
      'validates email, prevents duplicate sends and verifies an email code',
      (t) async {
    final auth = FakeAuth();
    await open(t, auth);
    final send = find.text('Send verification code');
    await t.enterText(find.byType(TextField), 'invalid');
    await t.tap(send);
    await t.pump();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(auth.sends, 0);
    await t.enterText(find.byType(TextField), 'guest@example.test');
    auth.pending = Completer<void>();
    await t.tap(send);
    await t.pump();
    expect(
        t
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Send verification code'))
            .onPressed,
        isNull);
    auth.pending!.complete();
    await t.pumpAndSettle();
    expect(auth.sends, 1);
    final resend = find.widgetWithText(TextButton, 'Resend code');
    expect(t.widget<TextButton>(resend).onPressed, isNull);
    await t.pump(const Duration(minutes: 1));
    await t.ensureVisible(resend);
    await t.tap(resend);
    await t.pumpAndSettle();
    expect(auth.sends, 2);
    final verify = find.text('Verify code');
    await t.enterText(find.byType(TextField).last, '000000');
    await t.tap(verify);
    await t.pumpAndSettle();
    expect(find.textContaining('Invalid or expired'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '123456');
    await t.tap(verify);
    await t.pumpAndSettle();
    expect(find.text('Signed in'), findsOneWidget);
    await t.tap(find.text('Sign out on this device'));
    await t.pumpAndSettle();
    expect(send, findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('handles network failures and rate limits', (t) async {
    final auth = FakeAuth()..sendError = StateError('offline');
    await open(t, auth);
    await t.enterText(find.byType(TextField), 'guest@example.test');
    final send = find.widgetWithText(FilledButton, 'Send verification code');
    await t.tap(send);
    await t.pumpAndSettle();
    expect(find.textContaining('Could not reach'), findsOneWidget);
    auth.sendError = const AuthException('rate limited', statusCode: '429');
    await t.tap(send);
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(send).onPressed, isNull);
    await t.pump(const Duration(minutes: 1));
    expect(t.widget<FilledButton>(send).onPressed, isNotNull);
  });

  testWidgets('reads the restored session and responds to session loss',
      (t) async {
    final auth = FakeAuth();
    auth.currentSession = auth.signedIn;
    await open(t, auth);
    expect(find.text('guest@example.test'), findsOneWidget);
    await auth.signOut();
    await t.pumpAndSettle();
    expect(find.text('Send verification code'), findsOneWidget);
  });
}
