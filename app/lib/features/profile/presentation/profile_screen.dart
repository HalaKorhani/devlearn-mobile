import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/countries.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/profile_repository.dart';
import '../domain/profile.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: profile.when(
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
          message: e is ApiException ? e.message : 'Could not load your profile.',
          onRetry: () => ref.invalidate(profileProvider),
          extra: TextButton(
            onPressed: () => ref.read(authControllerProvider.notifier).logout(),
            child: const Text('Log out'),
          ),
        ),
        data: (p) => RefreshIndicator(
          onRefresh: () => ref.refresh(profileProvider.future),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(child: _Content(profile: p)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Content extends ConsumerWidget {
  const _Content({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final p = profile;
    final name = '${p.firstName} ${p.lastName}'.trim();

    Future<void> signOutOthers() async {
      final messenger = ScaffoldMessenger.of(context);
      String text;
      try {
        text = await ref.read(authRepositoryProvider).signOutOthers() ?? 'Your other devices were signed out.';
      } on ApiException catch (e) {
        text = e.message;
      }
      messenger.showSnackBar(SnackBar(content: Text(text)));
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: CircleAvatar(
              radius: 44,
              foregroundImage: p.avatarUrl == null ? null : NetworkImage(p.avatarUrl!),
              child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: theme.textTheme.headlineMedium),
            ),
          ),
          const SizedBox(height: 12),
          Text(name, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
          Text(p.email, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          Card(
            child: Column(
              children: [
                _row('Country', p.country == null ? 'Not set' : countries[p.country] ?? p.country!),
                _row('Gender', genders[p.gender] ?? 'Not set'),
                _row('Time zone', p.timezone.replaceAll('_', ' ')),
                _row('Language', languages[p.language] ?? p.language),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Edit profile'),
                  onTap: () => context.push(Routes.editProfile, extra: p),
                ),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Notifications'),
                  onTap: () => context.push(Routes.notifications),
                ),
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Change password'),
                  onTap: () => context.push(Routes.changePassword),
                ),
                ListTile(
                  leading: const Icon(Icons.devices_other_outlined),
                  title: const Text('Sign out other devices'),
                  onTap: signOutOthers,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.logout),
            label: const Text('Log out'),
            onPressed: () => ref.read(authControllerProvider.notifier).logout(),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => ListTile(dense: true, title: Text(label), trailing: Text(value));
}
