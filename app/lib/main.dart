import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/push/firebase_push.dart';
import 'core/push/push_service.dart';
import 'core/routing/app_router.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final push = await FirebasePush.create();
  final container = ProviderContainer(overrides: [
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
      );
}
