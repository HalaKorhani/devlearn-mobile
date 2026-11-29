import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/presentation/auth_controller.dart';

/// Phase 1 placeholder: the real Home (streak, tracks, tips...) arrives in Phase 2.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! AuthSignedIn) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('DevLearn')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Hi ${auth.account.firstName}', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          const Card(
            child: ListTile(
              leading: Icon(Icons.construction_outlined),
              title: Text('Your tracks and lessons are coming to the app'),
              subtitle: Text('Until then, keep learning on the website. Your account is the same.'),
            ),
          ),
        ],
      ),
    );
  }
}

/// The bottom bar. Tracks and Career join it as they are built.
class Shell extends StatelessWidget {
  const Shell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: shell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
          ],
        ),
      );
}
