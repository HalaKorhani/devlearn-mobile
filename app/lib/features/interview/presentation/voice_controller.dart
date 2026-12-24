import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/network/api_exception.dart';
import '../../learning/domain/models.dart';
import '../data/interview_repository.dart';
import '../data/voice_devices.dart';
import '../domain/voice.dart';
import 'answer_recorder.dart';

enum VoicePhase { speaking, listening, thinking, retry, report }

/// Runs a voice interview, hands-free: the interviewer reads a question, recording starts by itself and stops after a
/// silence, the answer is saved and scored in the background, and the next question follows.
class VoiceController extends ChangeNotifier {
  VoiceController({required this.repo, required this.mic, required this.speaker, required this.questions, required this.leftSec})
      : recorder = AnswerRecorder(mic);

  final InterviewRepository repo;
  final Microphone mic;
  final Speaker speaker;
  final List<Json> questions;
  final AnswerRecorder recorder;
  int leftSec;

  VoicePhase phase = VoicePhase.speaking;
  int index = 0;
  String? notice;
  final turns = <Turn>[];

  final _lines = <String, Future<({String? url, String? text})?>>{};

  /// Every step the learner causes gets a new number; a step that finds another number has been overtaken and stops.
  int _step = 0;
  bool _disposed = false;

  /// The app is in the background, where phones mute the microphone: the interview waits.
  bool _away = false;
  set away(bool value) {
    _away = value;
    if (value) pause(_paused);
  }

  static const _paused = 'The interview is paused. Answer again when you are ready.';

  Json get question => questions[index];

  void start() => _ask(0, leadLine(0, questions.length));

  void _set(VoicePhase to, {String? message}) {
    if (_disposed) return;
    phase = to;
    notice = message;
    notifyListeners();
  }

  // ── the interviewer ────────────────────────────────────────────────────────

  Future<({String? url, String? text})?> _line({String? phrase, String? questionId}) =>
      _lines.putIfAbsent(phrase ?? questionId!, () async {
        try {
          return await repo.speak(phrase: phrase, questionId: questionId);
        } on ApiException {
          return null;
        }
      });

  Future<void> _say(int step, {String? phrase, Json? q}) async {
    final id = q?['id'] as String?;
    final line = await _line(phrase: phrase, questionId: id);
    if (step != _step) return;
    if (line?.url case final url?) {
      if (await speaker.playUrl(url)) return;
    }
    _lines.remove(phrase ?? id); // no audio, or a link that expired: ask again next time
    if (step != _step) return;
    final words = q == null ? line?.text : spokenQuestion(q);
    if (words != null) await speaker.say(words);
  }

  Future<void> _ask(int i, String lead) async {
    final step = ++_step;
    index = i;
    _set(VoicePhase.speaking);
    unawaited(_line(questionId: questions[i]['id'] as String));
    await _say(step, phrase: lead);
    if (step != _step) return;
    await _say(step, q: questions[i]);
    if (step != _step) return;
    if (i + 1 < questions.length) unawaited(_line(questionId: questions[i + 1]['id'] as String));
    await _listen(step);
  }

  // ── the learner ────────────────────────────────────────────────────────────

  Future<void> _listen(int step) async {
    if (_away) return _set(VoicePhase.retry, message: _paused);
    try {
      await recorder.start(
        maxSec: leftSec.clamp(5, maxAnswerSec),
        handsFree: true,
        onEnd: (heard) => heard ? done() : pause("We didn't hear anything. Check your microphone, then answer again."),
      );
    } catch (e) {
      debugPrint('recording failed: $e');
      if (step == _step) _set(VoicePhase.retry, message: 'The microphone could not be used. Close other apps that record, then try again.');
      return;
    }
    if (step != _step) return recorder.discard();
    _set(VoicePhase.listening);
  }

  void answerAgain() => _listen(++_step);

  /// The answer is complete: by the button, or after a silence.
  Future<void> done() async {
    if (phase != VoicePhase.listening) return;
    final step = ++_step;
    final i = index;
    final q = questions[i];
    _set(VoicePhase.thinking);
    try {
      final recording = await recorder.stop();
      await mic.discard(); // only the bytes are needed: nothing stays on the phone
      final heard = await repo.transcribe(recording.bytes, recording.durationSec, '${q['prompt']}', recording.speech);
      leftSec = heard['leftSec'] as int;
      if (heard['kind'] == 'repeat') {
        if (step == _step) unawaited(_ask(i, 'repeat'));
        return;
      }
      if (heard['kind'] == 'nothing') return _askToAnswer(step);
      final delivery = heard['delivery'] as Json;
      final id = await repo.answer(q['id'] as String, heard['text'] as String, recording.durationSec, delivery: delivery);
      // kept even when the interview was ended meanwhile: the report is open and shows it
      final turn = Turn.answered(q, answerId: id, text: heard['text'] as String, durationSec: recording.durationSec, delivery: delivery);
      _add(turn);
      unawaited(score(turn));
      if (step == _step) _next();
    } on ApiException catch (e) {
      if (step != _step) return;
      if (e.status == 402) {
        // today's voice minutes are used up
        leftSec = 0;
        end(message: e.message);
      } else if (e.status == 422) {
        await _askToAnswer(step);
      } else {
        _set(VoicePhase.retry, message: e.message);
      }
    } catch (e) {
      debugPrint('the answer could not be read: $e');
      if (step == _step) _set(VoicePhase.retry, message: 'The recording could not be read. Please answer again.');
    }
  }

  /// "Um" is not an answer: the interviewer asks again instead of scoring it.
  Future<void> _askToAnswer(int step) async {
    if (step != _step) return;
    _set(VoicePhase.speaking);
    await _say(step, phrase: 'no_answer');
    if (step == _step) await _listen(step);
  }

  void _next() {
    if (index + 1 < questions.length) {
      _ask(index + 1, leadLine(index + 1, questions.length));
    } else {
      end(goodbye: true);
    }
  }

  void _add(Turn turn) {
    turns
      ..removeWhere((t) => t.question['id'] == turn.question['id'])
      ..add(turn);
    if (!_disposed) notifyListeners();
  }

  Future<void> score(Turn turn) async {
    turn.scoreError = null;
    if (!_disposed) notifyListeners();
    try {
      turn.score = await repo.score(turn.answerId);
    } on ApiException catch (e) {
      turn.scoreError = e.message;
    }
    if (!_disposed) notifyListeners();
  }

  // ── controls ───────────────────────────────────────────────────────────────

  /// Stops the voice and the recording. False when another tap came in meanwhile.
  Future<bool> _interrupt() async {
    final step = ++_step;
    await Future.wait([speaker.stop(), recorder.discard()]);
    return step == _step && !_disposed;
  }

  Future<void> repeat() async {
    if (await _interrupt()) unawaited(_ask(index, 'repeat'));
  }

  /// Skips question [i]; a second quick tap, meant for the same question, does nothing.
  Future<void> skip(int i) async {
    if (i != index) return;
    if (!await _interrupt()) return;
    _add(Turn.skipped(question));
    _next();
  }

  /// Stops everything and waits for the learner (a call came in, the app went to the background).
  Future<void> pause(String message) async {
    if (phase != VoicePhase.speaking && phase != VoicePhase.listening) return;
    _set(VoicePhase.retry, message: message);
    await _interrupt();
  }

  void end({bool goodbye = false, String? message}) {
    final thinking = phase == VoicePhase.thinking;
    final step = ++_step;
    unawaited(speaker.stop());
    if (!thinking) unawaited(recorder.discard());
    _set(VoicePhase.report, message: message);
    if (goodbye) unawaited(_say(step, phrase: 'outro'));
  }

  @override
  void dispose() {
    _disposed = true;
    _step++;
    unawaited(speaker.stop());
    recorder.dispose();
    super.dispose();
  }
}
