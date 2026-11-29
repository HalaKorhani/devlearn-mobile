import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/push/push_service.dart';
import '../../../core/widgets/async_view.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../learning/domain/models.dart';

final _settingsProvider = FutureProvider.autoDispose<List<Json>>(
    (ref) async => listOf((await ref.watch(apiClientProvider).get('/settings/notifications')).data, (j) => j));

/// Which messages to get, and whether this phone receives them.
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends ConsumerState<NotificationSettingsScreen> {
  bool? _registered;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ref.read(pushServiceProvider).allowed().then((v) {
      if (mounted) setState(() => _registered = v);
    }, onError: (Object _) {});
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    final ok = await ref.read(pushRegistrationProvider).register();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _registered = ok;
    });
    _say(ok
        ? 'This phone will get your notifications.'
        : 'Not turned on. Allow notifications for DevLearn in your phone settings, then try again.');
  }

  Future<void> _set(Json item, bool enabled) async {
    setState(() => item['enabled'] = enabled);
    try {
      await ref.read(apiClientProvider).put('/settings/notifications', body: {'key': item['key'], 'enabled': enabled});
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => item['enabled'] = !enabled);
      _say(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(_settingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: AsyncView<List<Json>>(
        value: settings,
        onRetry: () => ref.invalidate(_settingsProvider),
        builder: (items) => PageList(
          children: [
            Card(
              child: ListTile(
                leading: Icon(_registered == true ? Icons.notifications_active : Icons.notifications_off_outlined),
                title: Text(_registered == true ? 'On for this phone' : 'Off for this phone'),
                trailing: _registered == true
                    ? null
                    : TextButton(onPressed: _busy ? null : _turnOn, child: const Text('Turn on')),
              ),
            ),
            const SectionTitle('What to send me'),
            const Text('These choices are shared with the website.'),
            for (final item in items)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${item['name']}'),
                subtitle: Text([
                  (item['channels'] as List).map((c) => c == 'in_app' ? 'in app' : c).join(', '),
                  if (item['sendTime'] != null) 'around ${item['sendTime']}',
                ].join(' · ')),
                value: item['enabled'] == true,
                onChanged: (v) => _set(item, v),
              ),
          ],
        ),
      ),
    );
  }
}
