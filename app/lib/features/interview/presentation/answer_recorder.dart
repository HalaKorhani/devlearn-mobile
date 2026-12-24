import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/voice_devices.dart';
import '../domain/voice.dart';

class Recording {
  const Recording(this.bytes, this.path, this.durationSec, this.speech);

  final Uint8List bytes;
  final String path;
  final int durationSec;
  final String speech;
}

/// Records one answer, with its live level and time. Stops by itself at the longest answer and, hands-free, after a
/// silence.
class AnswerRecorder extends ChangeNotifier {
  AnswerRecorder(this._mic);

  static const bars = 30;

  final Microphone _mic;
  final _watch = Stopwatch();
  StreamSubscription<double>? _levels;
  var _meter = SpeechMeter();
  bool _disposed = false;

  bool recording = false;

  /// The last levels, 0 to 1, for the moving bars.
  List<double> wave = List.filled(bars, 0);
  int get seconds => _watch.elapsed.inSeconds;

  /// [onEnd] is called when the recording should end by itself; `heard` is false when nobody spoke. Throws when the
  /// microphone cannot be used.
  Future<void> start({required int maxSec, required void Function(bool heard) onEnd, bool handsFree = false}) async {
    await _mic.start();
    if (_disposed) return _mic.discard();
    _meter = SpeechMeter();
    wave = List.filled(bars, 0);
    _watch
      ..reset()
      ..start();
    recording = true;
    notifyListeners();
    _levels = _mic.levels().listen((db) {
      _meter.add(db);
      wave = [...wave.skip(1), ((db.isFinite ? db : -60) / 60 + 1).clamp(0.0, 1.0)];
      notifyListeners();
      final silent = handsFree && _meter.quietFor >= (_meter.heard ? silenceStop : nothingHeard);
      if (silent || _watch.elapsed.inSeconds >= maxSec) {
        _stopListening();
        onEnd(_meter.heard);
      }
    });
  }

  void _stopListening() {
    _levels?.cancel();
    _levels = null;
    _watch.stop();
  }

  Future<Recording> stop() async {
    _stopListening();
    recording = false;
    final file = await _mic.stop();
    if (!_disposed) notifyListeners();
    final seconds = (_watch.elapsedMilliseconds / 1000).ceil().clamp(1, maxAnswerSec);
    // the server takes at most 200 seconds of frames
    final speech = _meter.speech;
    return Recording(file.bytes, file.path, seconds, speech.length > 2000 ? speech.substring(0, 2000) : speech);
  }

  /// Ends the recording, if any, and deletes it.
  Future<void> discard() async {
    _stopListening();
    recording = false;
    await _mic.discard();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopListening();
    super.dispose();
  }
}
