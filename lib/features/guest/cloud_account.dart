// FACULTY EXPLANATION:
// "Sign-in tells us who the user is. The database separately decides what that user may do
// in each trip."
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets.dart';
import '../personal/layout.dart';

// main supplies the Auth client when Supabase is available.
final cloudAuth = Provider<GoTrueClient?>((_) => null);

const emailCallback = 'io.spendly.app://login-callback/';
const invalidLink =
    'This link is invalid, expired, or already used. Request a fresh link on this device.';

// Carry a callback error from the app listener to the account screen.
final linkError = StateProvider<String?>((_) => null);

// Check whether this platform supports the configured email callback flow.
bool get supportsEmailLinks =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

// Exchange the callback code for a Supabase session and return a safe error message on
// failure.
Future<String?> exchangeEmailLink(GoTrueClient auth, Object? code) async {
  if (code is! String || code.isEmpty) return invalidLink;

  try {
    await auth.exchangeCodeForSession(code);
    return null;
  } on AuthRetryableFetchException {
    return 'Could not connect. Reconnect and open the email link again.';
  } catch (_) {
    return invalidLink;
  }
}

// This screen handles optional cloud sign-in and sign-out.
class CloudAccount extends ConsumerStatefulWidget {
  const CloudAccount({super.key});

  // Create the State that watches the session for this screen.
  @override
  ConsumerState<CloudAccount> createState() => _CloudAccountState();
}

// Keep track of email input, pending requests and session timers.
class _CloudAccountState extends ConsumerState<CloudAccount> {
  final email = TextEditingController();

  late final auth = ref.read(cloudAuth);

  StreamSubscription<AuthState>? subscription;
  Timer? expiry;
  Timer? cooldown;

  String? sentTo;
  String? message;
  bool busy = false;

  // Subscribe to authentication changes so a completed sign-in updates the screen.
  @override
  void initState() {
    super.initState();

    watchExpiry();

    subscription = auth?.onAuthStateChange.listen(
      (state) {
        if (!mounted) return;

        watchExpiry();

        if (state.event == AuthChangeEvent.signedOut ||
            state.event == AuthChangeEvent.signedIn) {
          sentTo = null;
          message = null;
        }

        setState(() {});
      },
      onError: (Object _) {
        if (!mounted) return;

        setState(() {
          message =
              'Could not refresh the cloud session. Check your connection.';
        });
      },
    );
  }

  // Schedule a check for when the current session expires.
  void watchExpiry() {
    expiry?.cancel();

    final end = auth?.currentSession?.expiresAt;
    if (end == null) return;

    final left = DateTime.fromMillisecondsSinceEpoch(end * 1000)
        .difference(DateTime.now());

    if (left > Duration.zero) {
      expiry = Timer(left, () {
        if (mounted) setState(() {});
      });
    }
  }

  // Stop auth listeners and timers and release the input controller.
  @override
  void dispose() {
    subscription?.cancel();
    expiry?.cancel();
    cooldown?.cancel();
    email.dispose();

    super.dispose();
  }

  // Start the countdown that spaces out requests for another email.
  void waitToResend() {
    cooldown?.cancel();

    cooldown = Timer(
      const Duration(minutes: 1),
      () {
        if (mounted) setState(() {});
      },
    );
  }

  // Run one account action at a time and translate failures into feedback the student can
  // use.
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;

    setState(() {
      busy = true;
      message = null;
    });

    try {
      await action();
    } on AuthException catch (error) {
      if (!mounted) return;

      if (error.statusCode == '429') {
        waitToResend();
        message =
            'Too many requests. Wait at least a minute before trying again.';
      } else if (error.code == 'email_address_not_authorized') {
        message =
            'The project email service cannot deliver to this address. Contact the project administrator.';
      } else if (error.code == 'otp_expired') {
        message = 'This link has expired. Request a new sign-in link.';
      } else {
        message = 'Authentication failed. Check your connection and try again.';
      }
    } catch (_) {
      if (mounted) {
        message = 'Could not reach the cloud service. Please try again.';
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  // GOOGLE SIGN-IN
  // Start Google OAuth through Supabase. The callback completes sign-in after account
  // selection.
  Future<void> signInWithGoogle() async {
    if (auth == null) return;

    await run(() async {
      final launched = await auth!.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: emailCallback,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );

      if (!launched && mounted) {
        message = 'Could not open Google Sign-In. Please try again.';
      }
    });
  }

  // EMAIL LINK SIGN-IN
  // Validate the email address and request a sign-in link using the app callback.
  void send() {
    final address = email.text.trim();

    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(address)) {
      setState(() {
        message = 'Enter a valid email address.';
      });
      return;
    }

    run(() async {
      ref.read(linkError.notifier).state = null;

      await auth!.signInWithOtp(
        email: address,
        emailRedirectTo: emailCallback,
      );

      if (!mounted) return;

      sentTo = address;
      waitToResend();

      message =
          'Check your email and open the sign-in link on this Android device.';
    });
  }

  // Show account controls for the current session or offer the available sign-in methods.
  @override
  Widget build(BuildContext context) {
    final session = auth?.currentSession;

    final user = session != null && !session.isExpired ? session.user : null;

    final waiting = cooldown?.isActive ?? false;

    return PageBody(
      [
        const Heading(
          'Cloud account',
          'Personal finances stay on this device.',
        ),
        if (auth == null)
          const Text(
            'Cloud sign-in is unavailable in this build. '
            'Guest mode is ready to use.',
          )
        else if (user != null) ...[
          InfoCard(
            'Signed in',
            user.email ?? user.id,
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () => run(
                      () => auth!.signOut(
                        scope: SignOutScope.local,
                      ),
                    ),
            child: const Text('Sign out on this device'),
          ),
        ] else ...[
          // GOOGLE LOGIN BUTTON
          OutlinedButton.icon(
            onPressed: busy ? null : signInWithGoogle,
            icon: const Icon(Icons.login),
            label: const Text('Continue with Google'),
          ),

          const SizedBox(height: 16),

          if (supportsEmailLinks) ...[
            const Text('Or sign in with email'),
            const SizedBox(height: 16),
            TextField(
              controller: email,
              enabled: !busy && sentTo == null,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Email address',
              ),
            ),
            const SizedBox(height: 12),
            if (sentTo == null)
              FilledButton(
                onPressed: busy || waiting ? null : send,
                child: const Text('Send sign-in link'),
              )
            else ...[
              TextButton(
                onPressed: busy || waiting ? null : send,
                child: const Text('Resend link'),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                          sentTo = null;
                          message = null;
                        }),
                child: const Text('Change email address'),
              ),
            ],
            if (waiting)
              const Text(
                'Sending another link is available after one minute.',
              ),
          ] else
            const Text(
              'Email-link sign-in is available on Android.',
            ),
        ],
        if (ref.watch(linkError) case final String error)
          Semantics(
            liveRegion: true,
            child: Text(error),
          ),
        if (busy) const LinearProgressIndicator(),
        if (message != null)
          Semantics(
            liveRegion: true,
            child: Text(message!),
          ),
      ],
      appBar: const SpendlyAppBar(
        backFallback: '/profile',
        showProfile: false,
      ),
      footer: const FinanceNav(4),
    );
  }
}
