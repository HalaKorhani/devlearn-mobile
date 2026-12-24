import 'dart:math';

import '../../learning/domain/models.dart';

/// Silence that ends an answer in the voice interview, once the learner has started speaking.
const silenceStop = Duration(seconds: 5);

/// When nothing at all is heard for this long, the recording is dropped instead of being sent.
const nothingHeard = Duration(seconds: 45);
const maxAnswerSec = 180;

/// How often the microphone level is read.
const frame = Duration(milliseconds: 100);

class VoiceAccess {
  const VoiceAccess({this.allowed = false, this.interview = false, this.leftSec = 0});

  factory VoiceAccess.fromJson(Json j) => VoiceAccess(
        allowed: j['allowed'] == true,
        interview: j['interview'] == true,
        leftSec: (j['leftSec'] as num?)?.toInt() ?? 0,
      );

  /// May answer out loud.
  final bool allowed;

  /// May also take the hands-free voice interview (Pro and Ultra).
  final bool interview;
  final int leftSec;
}

/// Tells speech from silence in the microphone's level (dBFS, 0 is the loudest). A phone's level depends on the phone and
/// the room, so speech is what stands clearly above the quietest moment of the last ten seconds.
class SpeechMeter {
  final _recent = <double>[];
  final _speech = StringBuffer();
  int _quietFrames = 0;
  bool heard = false;

  /// True when this frame holds a voice.
  bool add(double db) {
    // just after starting, phones report "no signal yet" as a huge negative number
    final level = db.isFinite ? db.clamp(-75.0, 0.0) : -75.0;
    if (level > -75) {
      _recent.add(level);
      if (_recent.length > 100) _recent.removeAt(0);
    }
    final floor = _recent.isEmpty ? -75.0 : _recent.reduce(min);
    final speaking = level > (floor + 12).clamp(-45.0, -20.0);
    _speech.write(speaking ? '1' : '0');
    if (speaking) {
      heard = true;
      _quietFrames = 0;
    } else {
      _quietFrames++;
    }
    return speaking;
  }

  Duration get quietFor => frame * _quietFrames;

  /// One character per frame: 1 for speech, 0 for silence.
  String get speech => _speech.toString();
}

/// 95 seconds as "1:35".
String clock(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

const _moveOn = ['next', 'next2', 'next3', 'next4'];

/// What the interviewer says before question [index]: a different way to move on each time.
String leadLine(int index, int total) =>
    index == 0 ? 'intro' : (index == total - 1 ? 'last' : _moveOn[(index - 1) % _moveOn.length]);

/// The words of a question, for the phone's own voice. The code itself stays on screen.
String spokenQuestion(Json q) {
  final prompt = '${q['prompt']}'.replaceAll('`', '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return q['codeSnippet'] == null ? prompt : '$prompt Have a look at the code on your screen.';
}

int answerSec(Json q) => (q['answerSec'] as num?)?.toInt() ?? 120;

/// One question of a voice interview: what was said and how it was scored.
class Turn {
  Turn.answered(this.question, {required this.answerId, required this.text, required this.durationSec, required this.delivery})
      : skipped = false;
  Turn.skipped(this.question)
      : skipped = true,
        answerId = '',
        text = '',
        durationSec = 0,
        delivery = const {};

  final Json question;
  final bool skipped;
  final String answerId, text;
  final int durationSec;
  final Json delivery;
  Json? score;
  String? scoreError;

  bool get scoring => !skipped && score == null && scoreError == null;
  int? get points => (score?['score'] as num?)?.toInt();
}

/// The report over all answers. The rules are the website's (voiceInterview.ts, buildReport).
class VoiceReport {
  VoiceReport(this.turns);

  final List<Turn> turns;

  late final answered = turns.where((t) => !t.skipped).toList();
  late final _weakestFirst = answered.where((t) => t.points != null).toList()
    ..sort((a, b) => a.points!.compareTo(b.points!));

  int get scoring => answered.where((t) => t.scoring).length;
  int get totalSec => answered.fold(0, (sum, t) => sum + t.durationSec);

  /// The average of the scored answers; null until one is scored.
  int? get overall => _weakestFirst.isEmpty
      ? null
      : (_weakestFirst.fold(0, (sum, t) => sum + t.points!) / _weakestFirst.length).round();

  String get band => switch (overall) { null => '', >= 70 => 'Strong answers', >= 40 => 'Partly there', _ => 'Needs work' };

  /// The gaps of the weakest answers first, then the delivery tips that came up most.
  List<String> get improvements {
    final gaps = [
      for (final t in _weakestFirst) ...[..._feedback(t, 'missing').take(1), ?_tip(t)],
    ];
    final delivery = [for (final t in answered) ...strings(t.delivery['tips'])];
    return _most([...gaps.take(3), ..._most(delivery, 2)], 4);
  }

  List<String> get strengths => _most([for (final t in _weakestFirst.reversed) ..._feedback(t, 'strengths').take(1)], 3);

  /// How the learner sounded over all answers, in the shape of one answer's delivery.
  Json get delivery {
    int sum(String key) => answered.fold(0, (n, t) => n + ((t.delivery[key] as num?)?.toInt() ?? 0));
    final words = sum('words');
    return {
      if (totalSec >= 10 && words >= 20) 'pace_wpm': (words / (totalSec / 60)).round(),
      'filler_words': sum('filler_words'),
      'hedges': sum('hedges'),
      'long_pauses': sum('long_pauses'),
    };
  }

  static List<String> _feedback(Turn t, String key) => strings((t.score?['feedback'] as Json?)?[key]);

  static String? _tip(Turn t) {
    final tip = (t.score?['feedback'] as Json?)?['tip'] as String? ?? '';
    return tip.isEmpty ? null : tip;
  }

  static List<String> _most(List<String> items, int n) {
    final count = <String, int>{};
    for (final i in items) {
      count[i] = (count[i] ?? 0) + 1;
    }
    // equal counts keep their order (List.sort does not promise that)
    final keys = count.keys.toList();
    final order = [for (var i = 0; i < keys.length; i++) i]
      ..sort((a, b) => count[keys[a]] == count[keys[b]] ? a - b : count[keys[b]]! - count[keys[a]]!);
    return [for (final i in order.take(n)) keys[i]];
  }
}

List<String> strings(Object? v) => [for (final s in v as List? ?? const []) '$s'];
