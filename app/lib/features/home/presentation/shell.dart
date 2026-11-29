import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/push/push_service.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../learning/data/learning_repository.dart';

/// The bottom bar. It also notes, at most once an hour, that the app is in use.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(onResume: _ping);
  String? _pinged;

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _ping();
    // logged in and onboarded: ask about notifications, then open whatever notification was tapped
    ref.read(pushRegistrationProvider).register();
    _openTapped();
  }

  void _openTapped() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final path = ref.read(tappedNotificationProvider);
      if (path == null) return;
      ref.read(tappedNotificationProvider.notifier).state = null;
      context.push(pushRoute(path));
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _ping() async {
    final hour = DateTime.now().toIso8601String().substring(0, 13);
    if (hour == _pinged) return;
    _pinged = hour;
    try {
      await ref.read(learningRepositoryProvider).visit();
    } catch (_) {
      _pinged = null; // not important enough to tell anyone; try again next time
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tappedNotificationProvider, (_, path) {
      if (path != null) _openTapped();
    });
    return Scaffold(
        body: widget.shell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: widget.shell.currentIndex,
          onDestinationSelected: (i) => widget.shell.goBranch(i, initialLocation: i == widget.shell.currentIndex),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Tracks'),
            NavigationDestination(icon: Icon(Icons.description_outlined), selectedIcon: Icon(Icons.description), label: 'CV'),
            NavigationDestination(icon: Icon(Icons.mic_none), selectedIcon: Icon(Icons.mic), label: 'Interview'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
          ],
        ),
      );
  }
}
