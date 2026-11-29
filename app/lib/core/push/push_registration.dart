import 'dart:async';

import 'package:flutter/foundation.dart';

import '../network/api_client.dart';
import 'push_service.dart';

/// Tells the server which phone to notify. Failures are not shown: the app works without notifications.
class PushRegistration {
  PushRegistration(this._api, this._push);

  final ApiClient _api;
  final PushService _push;

  String? _token;
  StreamSubscription<String>? _changes;

  /// For the logged-in learner. Answers whether the phone is registered.
  Future<bool> register() async {
    try {
      final token = await _push.enable();
      if (token == null) return false;
      await _send(token);
      _changes ??= _push.tokenChanges.listen((t) => _send(t).catchError((Object _) {}));
      return true;
    } catch (e) {
      debugPrint('Could not register for notifications: $e');
      return false;
    }
  }

  Future<void> _send(String token) async {
    await _api.post('/devices/register', body: {'token': token, 'platform': 'android'});
    _token = token;
  }

  /// Before logging out, while the server still knows who is asking: the next person on this phone must not get
  /// this learner's messages.
  Future<void> unregister({bool tellServer = true}) async {
    try {
      // not awaited: nothing depends on it, and logging out must not wait for it
      unawaited(_changes?.cancel());
      _changes = null;
      if (tellServer) {
        final token = _token ?? (await _push.allowed() ? await _push.enable() : null);
        if (token != null) await _api.delete('/devices', body: {'token': token});
      }
    } catch (_) {
      // offline: forgetting the token below makes the old one dead, and the sender deletes it
    }
    try {
      await _push.forget();
    } catch (_) {
      // nothing to forget
    }
    _token = null;
  }
}
