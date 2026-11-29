import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';
import '../../../core/widgets/form_widgets.dart';
import 'auth_controller.dart';

class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 72});
  final double size;

  @override
  Widget build(BuildContext context) =>
      Center(child: Image.asset('assets/brand/logo-mark.png', height: size, semanticLabel: 'DevLearn'));
}

/// Shown while the saved session is checked, and when the server cannot be reached.
class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final controller = ref.read(authControllerProvider.notifier);
    return Scaffold(
      body: auth is AuthUnreachable
          ? ErrorView(
              message: auth.message,
              onRetry: controller.restore,
              extra: TextButton(onPressed: controller.logout, child: const Text('Log out')),
            )
          : const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [Logo(), SizedBox(height: 24), Center(child: CircularProgressIndicator())],
            ),
    );
  }
}

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final theme = Theme.of(context);
    return FormPage(
      header: const Logo(size: 96),
      children: [
        Text('DevLearn', textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 12),
        Text(
          'Learn to code step by step, test yourself, and get ready for your next job.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 32),
        if (auth is AuthSignedOut) Messages(error: auth.notice),
        FilledButton(onPressed: () => context.push(Routes.signup), child: const Text('Create account')),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: () => context.push(Routes.login), child: const Text('Log in')),
      ],
    );
  }
}
