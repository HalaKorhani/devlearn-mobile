import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../../learning/domain/models.dart';
import '../data/cv_repository.dart';

enum SaveStatus { saved, dirty, saving, error, conflict }

/// Holds the CV being edited and saves it after a short pause in typing, like the website.
class CvEditorController extends ChangeNotifier {
  CvEditorController(this._repo, this.id, Json data, {this.delay = const Duration(milliseconds: 1500)})
      : cv = data['cv'] as Json,
        template = data['template'] as String? ?? 'clean',
        ats = data['ats'] as Json,
        completion = data['completion'] as Json,
        _updatedAt = data['updatedAt'] as String;

  final CvRepository _repo;
  final String id;
  final Duration delay;

  Json cv;
  String template;
  Json ats;
  Json completion;
  String _updatedAt;

  SaveStatus status = SaveStatus.saved;
  String? error;

  Timer? _timer;
  int _version = 0;
  int _saved = 0;
  Future<void>? _running;
  bool _disposed = false;

  Json get person => cv['person'] as Json;
  List<dynamic> section(String key) => cv[key] as List<dynamic>;

  /// Call after changing [cv].
  void changed() {
    _version++;
    if (status != SaveStatus.conflict) status = SaveStatus.dirty;
    _timer?.cancel();
    _timer = Timer(delay, saveNow);
    _notify();
  }

  /// Saves what is pending. Answers whether the server now has the latest version.
  Future<bool> saveNow() async {
    _timer?.cancel();
    while (_running != null) {
      await _running;
    }
    if (status == SaveStatus.conflict) return false;
    if (_version == _saved) return true;
    await (_running = _save().whenComplete(() => _running = null));
    if (_version == _saved) return true;
    // edits made while saving are sent right away; a refused version is not retried by itself
    return status == SaveStatus.dirty ? saveNow() : false;
  }

  Future<void> _save() async {
    final version = _version;
    status = SaveStatus.saving;
    error = null;
    _notify();
    try {
      final result = await _repo.save(id, cv, _updatedAt);
      _updatedAt = result['updatedAt'] as String;
      ats = result['ats'] as Json;
      completion = result['completion'] as Json;
      _saved = version;
      status = _version == version ? SaveStatus.saved : SaveStatus.dirty;
    } on ApiException catch (e) {
      status = e.status == 409 ? SaveStatus.conflict : SaveStatus.error;
      error = e.message;
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
