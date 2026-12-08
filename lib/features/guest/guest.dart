import '../../core/schema.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';

class Welcome extends StatelessWidget {
  const Welcome({super.key});
  @override
  Widget build(BuildContext context) => PageBody([
        const Heading('Welcome to spendly', 'Your money, made simple.'),
        const InfoCard('Stay in control of every rupee',
            'Track daily spending, split trip costs and manage what you owe.',
            dark: true),
        const InfoCard('Works without internet',
            'Your records stay on this device until you choose to back them up.'),
        const InfoCard('Personal + group expenses',
            'One simple place for student finances.'),
        FilledButton(
            onPressed: () => context.push('/setup'),
            child: const Text('Get started')),
        const SizedBox(height: 12),
        const Text('No account required · Guest mode available',
            style: TextStyle(fontSize: 11, color: muted))
      ], appBar: const SpendlyAppBar(showProfile: false));
}

class Setup extends ConsumerStatefulWidget {
  const Setup({super.key});
  @override
  ConsumerState<Setup> createState() => _SetupState();
}

class _SetupState extends ConsumerState<Setup> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final budget = TextEditingController(text: '20000');
  bool saving = false;
  @override
  void dispose() {
    name.dispose();
    budget.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final db = await ref.read(databaseProvider.future);
      await db.transaction((txn) async {
        await txn.insert('profile', {
          'id': 1,
          'name': name.text.trim().isEmpty ? 'Guest' : name.text.trim(),
          'budget': parsePaise(budget.text)!
        });
        await txn.insert('budgets', {
          'month': monthKey(DateTime.now()),
          'category': '',
          'amount': parsePaise(budget.text)!
        });
      });
      if (!mounted) return;
      ref.invalidate(dashboardProvider);
      context.go('/');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not save your profile. Please retry.')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PageBody([
        const Heading('Set up your profile', 'A few details to get started.'),
        Form(
            key: form,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Your name'),
                  TextFormField(
                      controller: name,
                      maxLength: 60,
                      decoration: const InputDecoration(
                          hintText: 'e.g. Alex', counterText: '')),
                  const SizedBox(height: 13),
                  const Text('Preferred currency'),
                  const InputDecorator(
                      decoration: InputDecoration(),
                      child: Text('INR · Indian Rupee')),
                  const SizedBox(height: 13),
                  const Text('Monthly budget'),
                  TextFormField(
                      controller: budget,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(prefixText: '₹ '),
                      validator: (s) => parsePaise(s ?? '') == null
                          ? 'Enter rupees with up to two decimal places'
                          : null),
                  const SizedBox(height: 13),
                  const InfoCard(
                      'Guest profile', 'Your expenses are stored locally.'),
                  FilledButton(
                      onPressed: saving ? null : save,
                      child: Text(saving ? 'Saving…' : 'Continue as guest'))
                ]))
      ], appBar: const SpendlyAppBar(showProfile: false, backFallback: '/'));
}
