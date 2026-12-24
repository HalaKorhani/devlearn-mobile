import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:record/record.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../domain/voice.dart';

/// The phone's microphone. Tests use their own.
abstract class Microphone {
  /// Asks for permission when needed.
  Future<bool> allowed();
  Future<void> start();

  /// The level in dBFS, once every [frame] while recording.
  Stream<double> levels();

  /// Ends the recording. The file stays for listening back until [discard].
  Future<({Uint8List bytes, String path})> stop();
  Future<void> discard();
  Future<void> dispose();
}

/// What plays sound: the interviewer's audio, a recording, or the phone's own voice. Every call ends when the sound does,
/// or on [stop].
abstract class Speaker {
  /// False when it could not be played.
  Future<bool> playUrl(String url);
  Future<bool> playFile(String path);
  Future<void> say(String text);
  Future<void> stop();
  Future<void> dispose();
}

final microphoneProvider = Provider.autoDispose<Microphone>((ref) {
  final mic = _PhoneMicrophone();
  ref.onDispose(mic.dispose);
  return mic;
});

final speakerProvider = Provider.autoDispose<Speaker>((ref) {
  final speaker = _PhoneSpeaker();
  ref.onDispose(speaker.dispose);
  return speaker;
});

/// Keeps the screen on: nobody touches it during a voice interview.
final keepAwakeProvider = Provider<Future<void> Function(bool)>((_) => (on) => WakelockPlus.toggle(enable: on));

class _PhoneMicrophone implements Microphone {
  final _recorder = AudioRecorder();
  String? _path;

  @override
  Future<bool> allowed() => _recorder.hasPermission();

  @override
  Future<void> start() async {
    await discard();
    // the app's private cache folder
    _path = '${Directory.systemTemp.path}/answer_${DateTime.now().microsecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 48000,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
      ),
      path: _path!,
    );
  }

  @override
  Stream<double> levels() => _recorder.onAmplitudeChanged(frame).map((a) => a.current);

  @override
  Future<({Uint8List bytes, String path})> stop() async {
    final path = await _recorder.stop() ?? _path!;
    return (bytes: await File(path).readAsBytes(), path: path);
  }

  @override
  Future<void> discard() async {
    final path = _path;
    _path = null;
    if (await _recorder.isRecording()) await _recorder.stop();
    if (path == null) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> dispose() async {
    try {
      await discard();
    } finally {
      await _recorder.dispose();
    }
  }
}

class _PhoneSpeaker implements Speaker {
  final _player = AudioPlayer();
  final _tts = FlutterTts();
  Completer<bool>? _playing;

  @override
  Future<bool> playUrl(String url) => _play(UrlSource(url));

  @override
  Future<bool> playFile(String path) => _play(DeviceFileSource(path));

  Future<bool> _play(Source source) async {
    await stop();
    final done = _playing = Completer<bool>();
    void end(bool played) {
      if (!done.isCompleted) done.complete(played);
    }

    final complete = _player.onPlayerComplete.listen((_) => end(true), onError: (_) => end(false));
    try {
      await _player.play(source).timeout(const Duration(seconds: 10));
      return await done.future;
    } catch (e) {
      debugPrint('audio could not be played: $e');
      return done.isCompleted;
    } finally {
      await complete.cancel();
    }
  }

  @override
  Future<void> say(String text) async {
    await stop();
    final done = _playing = Completer<bool>();
    void end() {
      if (!done.isCompleted) done.complete(true);
    }

    try {
      _tts
        ..setCompletionHandler(end)
        ..setCancelHandler(end)
        ..setErrorHandler((_) => end());
      await _tts.setLanguage('en-US');
      await _tts.speak(text);
      // a phone without a voice may never answer: a generous guess of how long the words take
      await done.future.timeout(Duration(seconds: 5 + text.length ~/ 8), onTimeout: () => true);
    } catch (e) {
      debugPrint('the phone has no voice: $e');
    }
  }

  @override
  Future<void> stop() async {
    final playing = _playing;
    _playing = null;
    if (playing == null || playing.isCompleted) return;
    playing.complete(true);
    await _player.stop();
    await _tts.stop();
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _player.dispose();
  }
}
