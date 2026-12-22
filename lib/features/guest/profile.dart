// FACULTY EXPLANATION:
// "I use this screen to manage the local profile and open optional cloud settings."
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/store.dart';
import '../../core/widgets.dart';
import '../personal/layout.dart';
import '../planning/forms.dart';

// This Riverpod consumer reads the current student profile.
class Profile extends ConsumerWidget {
  const Profile({super.key});
  // Display the local name, provide an edit dialog and link to budgets, reminders, reports
  // and sign-in.
  @override
  Widget build(BuildContext context, WidgetRef ref) => PageBody([
        const Heading('Profile & settings', 'Your preferences and data.'),
        ref.watch(dashboardProvider).when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => Retry(() => ref.invalidate(dashboardProvider)),
            data: (data) {
              if (data == null) {
                return const Text('Set up a guest profile first.');
              }
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InfoCard('${data.name} · Guest profile',
                        'Personal records on this device',
                        dark: true),
                    ListTile(
                        title: const Text('Cloud account'),
                        subtitle: const Text('Optional email sign-in'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/profile/account')),
                    const Text('Preferences'),
                    const InfoCard('Currency', 'INR · Indian Rupee'),
                    ListTile(
                        title: const Text('Monthly budget'),
                        subtitle: Text(rupees(data.budget)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/profile/budget')),
                    ListTile(
                        title: const Text('Payment reminders'),
                        subtitle: const Text(
                            'Manage recurring payments and calendar reminders'),
                        onTap: () => context.push('/profile/reminders')),
                    ListTile(
                        title: const Text('Export your data'),
                        subtitle:
                            const Text('Reports & insights · PDF and CSV'),
                        onTap: () => context.push('/reports?from=profile')),
                    const InfoCard('About SPENDLY',
                        'Student Finance App · Version 1.0.0 (1)'),
                    const InfoCard(
                        'Your data', 'Records are saved on this device.'),
                    FilledButton(
                        child: const Text('Edit profile'),
                        onPressed: () {
                          var name = data.name;
                          showDialog(
                              context: context,
                              builder: (_) => PlanningForm(
                                  title: 'Edit profile',
                                  fields: [
                                    TextFormField(
                                        initialValue: name,
                                        maxLength: 60,
                                        decoration: const InputDecoration(
                                            labelText: 'Guest name'),
                                        validator: (s) =>
                                            s == null || s.trim().isEmpty
                                                ? 'Enter a name'
                                                : null,
                                        onChanged: (s) => name = s)
                                  ],
                                  save: () async {
                                    await (await ref
                                            .read(databaseProvider.future))
                                        .update(
                                            'profile', {'name': name.trim()},
                                            where: 'id=1');
                                    ref.invalidate(dashboardProvider);
                                  }));
                        })
                  ]);
            })
      ],
          appBar: const SpendlyAppBar(backFallback: '/', showProfile: false),
          footer: const FinanceNav(4));
}
