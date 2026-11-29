import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The last answers seen, so reading still works without a connection. Cleared on logout.
abstract class ResponseCache {
  Future<Map<String, dynamic>?> read(String key);
  Future<void> write(String key, Map<String, dynamic> value);
  Future<void> clear();
}

/// Screens whose content is worth keeping: things the learner reads. Editors, quizzes and the tutor are not kept,
/// since working from an old copy of those would mislead.
final _readable = RegExp(
  r'^/(home|profile|domains|cvs|technologies(\?.*|/[^/?]+)?|topics/[^/?]+|lessons/[^/?]+|interview/plans(/[^/?]+)?)$',
);

bool isCacheable(String path) => _readable.hasMatch(path);

class PrefsCache implements ResponseCache {
  static const _index = 'cache_keys';
  static const _max = 80;
  final _prefs = SharedPreferencesAsync();

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final text = await _prefs.getString('cache:$key');
      return text == null ? null : jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, Map<String, dynamic> value) async {
    try {
      await _prefs.setString('cache:$key', jsonEncode(value));
      // the oldest entries go first once there are many
      final keys = [...(await _prefs.getStringList(_index) ?? <String>[])..remove(key), key];
      while (keys.length > _max) {
        await _prefs.remove('cache:${keys.removeAt(0)}');
      }
      await _prefs.setStringList(_index, keys);
    } catch (_) {
      // a full or broken store only means nothing is shown offline
    }
  }

  @override
  Future<void> clear() async {
    try {
      for (final key in await _prefs.getStringList(_index) ?? <String>[]) {
        await _prefs.remove('cache:$key');
      }
      await _prefs.remove(_index);
    } catch (_) {
      // nothing to remove
    }
  }
}
