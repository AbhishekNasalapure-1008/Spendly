import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets.dart';
import '../personal/layout.dart';

final cloudAuth = Provider<GoTrueClient?>((_) => null);

class CloudAccount extends ConsumerStatefulWidget {
  const CloudAccount({super.key});

  @override
  ConsumerState<CloudAccount> createState() => _CloudAccountState();
}

class _CloudAccountState extends ConsumerState<CloudAccount> {
  final email = TextEditingController();
  final code = TextEditingController();
  late final auth = ref.read(cloudAuth);
  StreamSubscription<AuthState>? subscription;
  Timer? expiry;
  Timer? cooldown;
  String? sentTo;
  String? message;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    watchExpiry();
    subscription = auth?.onAuthStateChange.listen((state) {
      watchExpiry();
      if (state.event == AuthChangeEvent.signedOut ||
          state.event == AuthChangeEvent.signedIn) {
        sentTo = null;
        code.clear();
        message = null;
      }
      setState(() {});
    }, onError: (Object _) {
      setState(() => message =
          'Could not refresh the cloud session. Check your connection.');
    });
  }

  void watchExpiry() {
    expiry?.cancel();
    final end = auth?.currentSession?.expiresAt;
    if (end == null) return;
    final left = DateTime.fromMillisecondsSinceEpoch(end * 1000)
        .difference(DateTime.now());
    if (left > Duration.zero) expiry = Timer(left, () => setState(() {}));
  }

  @override
  void dispose() {
    subscription?.cancel();
    expiry?.cancel();
    cooldown?.cancel();
    email.dispose();
    code.dispose();
    super.dispose();
  }

  void waitToResend() {
    cooldown?.cancel();
    cooldown = Timer(const Duration(minutes: 1), () => setState(() {}));
  }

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
        message =
            'Invalid or expired code. Check your email or request a new code.';
      } else {
        message = 'Authentication failed. Check your connection and try again.';
      }
    } catch (_) {
      if (mounted) {
        message = 'Could not reach the cloud service. Please try again.';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void send() {
    final address = email.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(address)) {
      setState(() => message = 'Enter a valid email address.');
      return;
    }
    run(() async {
      await auth!.signInWithOtp(email: address);
      if (!mounted) return;
      sentTo = address;
      code.clear();
      waitToResend();
      message = 'Check your email for the verification code.';
    });
  }

  void verify() {
    final token = code.text.trim();
    if (!RegExp(r'^\d{6,10}$').hasMatch(token)) {
      setState(() => message = 'Enter the numeric code from your email.');
      return;
    }
    run(() async {
      await auth!.verifyOTP(email: sentTo!, token: token, type: OtpType.email);
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = auth?.currentSession;
    final user = session != null && !session.isExpired ? session.user : null;
    final waiting = cooldown?.isActive ?? false;
    return PageBody([
      const Heading('Cloud account', 'Personal finances stay on this device.'),
      if (auth == null)
        const Text(
            'Cloud sign-in is unavailable in this build. Guest mode is ready to use.')
      else if (user != null) ...[
        InfoCard('Signed in', user.email ?? user.id),
        FilledButton(
            onPressed: busy
                ? null
                : () => run(() => auth!.signOut(scope: SignOutScope.local)),
            child: const Text('Sign out on this device')),
      ] else ...[
        TextField(
            controller: email,
            enabled: !busy && sentTo == null,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Email address')),
        const SizedBox(height: 12),
        if (sentTo == null)
          FilledButton(
              onPressed: busy || waiting ? null : send,
              child: const Text('Send verification code'))
        else ...[
          TextField(
              controller: code,
              enabled: !busy,
              keyboardType: TextInputType.number,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10)
              ],
              decoration:
                  const InputDecoration(labelText: 'Verification code')),
          FilledButton(
              onPressed: busy ? null : verify,
              child: const Text('Verify code')),
          TextButton(
              onPressed: busy || waiting ? null : send,
              child: const Text('Resend code')),
          TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                        sentTo = null;
                        code.clear();
                        message = null;
                      }),
              child: const Text('Change email address')),
        ],
        if (waiting)
          const Text('Sending another code is available after one minute.'),
      ],
      if (busy) const LinearProgressIndicator(),
      if (message != null) Semantics(liveRegion: true, child: Text(message!)),
    ],
        appBar:
            const SpendlyAppBar(backFallback: '/profile', showProfile: false),
        footer: const FinanceNav(4));
  }
}
