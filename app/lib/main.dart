import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/push/firebase_push.dart';
import 'core/push/push_service.dart';
import 'core/routing/app_router.dart';
import 'core/storage/response_cache.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/auth_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final push = await FirebasePush.create();
  final container = ProviderContainer(overrides: [
    responseCacheProvider.overrideWithValue(PrefsCache()),
    if (push != null) pushServiceProvider.overrideWithValue(push),
  ]);
  push?.start((path) => container.read(tappedNotificationProvider.notifier).state = path).catchError((Object e) {
    debugPrint('Notifications could not start: $e');
  });
  runApp(UncontrolledProviderScope(container: container, child: const DevLearnApp()));
}

class DevLearnApp extends ConsumerWidget {
  const DevLearnApp({super.key, this.webFonts = true});

  /// Tests turn this off: the fonts are fetched from the internet on first use.
  final bool webFonts;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
        title: 'DevLearn',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light, webFonts: webFonts),
        darkTheme: buildTheme(Brightness.dark, webFonts: webFonts),
        routerConfig: ref.watch(routerProvider),
        builder: (context, child) => _OfflineBanner(child: child!),
      );
}

/// A strip at the bottom while the server cannot be reached.
class _OfflineBanner extends ConsumerWidget {
  const _OfflineBanner({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // saved content only exists for someone who is logged in
    final offline = ref.watch(offlineProvider) && ref.watch(authControllerProvider) is AuthSignedIn;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(
          // the banner takes the space under the screen, so the screen no longer needs its own bottom inset
          child: MediaQuery.removePadding(context: context, removeBottom: offline, child: child),
        ),
        if (offline)
          Material(
            color: scheme.inverseSurface,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.cloud_off, size: 18, color: scheme.onInverseSurface),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'No connection. Saved content is shown.',
                        style: TextStyle(color: scheme.onInverseSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
