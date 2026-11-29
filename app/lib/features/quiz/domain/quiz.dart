import '../../learning/domain/models.dart';

class QuizInfo {
  QuizInfo(Json j)
      : title = j['title'] as String,
        trackSlug = j['trackSlug'] as String?,
        unlocked = j['unlocked'] == true;

  final String title;
  final String? trackSlug;
  final bool unlocked;
}

class Option {
  Option(Json j)
      : id = j['id'] as String,
        text = j['text'] as String;

  final String id, text;
}

/// The server's verdict on one answer. It only exists once the learner has committed to an option.
class Verdict {
  Verdict(Json j)
      : optionId = j['optionId'] as String,
        correctOptionId = j['correctOptionId'] as String,
        isCorrect = j['isCorrect'] == true,
        explanation = j['explanation'] as String? ?? '';

  final String optionId, correctOptionId, explanation;
  final bool isCorrect;
}

class Question {
  Question(Json j)
      : id = j['id'] as String,
        prompt = j['prompt'] as String,
        code = j['codeSnippet'] as String?,
        options = listOf(j['options'], Option.new),
        verdict = j['answer'] == null ? null : Verdict(j['answer'] as Json);

  final String id, prompt;
  final String? code;
  final List<Option> options;
  Verdict? verdict;
}

class Attempt {
  Attempt(Json j)
      : id = j['id'] as String,
        secondsLeft = (j['secondsLeft'] as num?)?.toInt(),
        questions = listOf(j['questions'], Question.new);

  final String id;
  final int? secondsLeft;
  final List<Question> questions;

  /// Where to open: the first question without an answer, or the last one when all are answered.
  int get firstOpen {
    final i = questions.indexWhere((q) => q.verdict == null);
    return i == -1 ? (questions.isEmpty ? 0 : questions.length - 1) : i;
  }
}

class QuizResult {
  QuizResult(Json j)
      : title = j['title'] as String? ?? 'Quiz',
        trackSlug = j['trackSlug'] as String?,
        scorePct = (j['scorePct'] as num).round(),
        passed = j['passed'] == true,
        passMark = (j['passMark'] as num?)?.toInt() ?? 70,
        correct = (j['correct'] as num).toInt(),
        wrong = (j['wrong'] as num).toInt(),
        durationSec = (j['durationSec'] as num?)?.toInt(),
        skills = [for (final s in j['skillsUnlocked'] as List? ?? const []) s as String],
        review = [for (final r in j['review'] as List? ?? const []) r as Json];

  final String title;
  final String? trackSlug;
  final int scorePct, passMark, correct, wrong;
  final int? durationSec;
  final bool passed;
  final List<String> skills;
  final List<Json> review;
}

/// "4:05" for 245 seconds; "—" when unknown.
String formatTime(int? seconds) {
  if (seconds == null || seconds < 0) return '—';
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// The line above the rankings: the learner's own place.
String rankHeadline(Json board) {
  final total = board['total'] as int? ?? 0;
  final me = board['me'] as Json?;
  if (me == null) {
    if (total == 0) return 'No one has finished this quiz yet.';
    return '$total learner${total == 1 ? ' has' : 's have'} finished this quiz.';
  }
  if (total == 1) return "You're the first to finish this quiz.";
  return "You're #${me['rank']} of $total on this quiz.";
}
