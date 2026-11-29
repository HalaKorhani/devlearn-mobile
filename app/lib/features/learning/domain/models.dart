/// What the learning endpoints return.
typedef Json = Map<String, dynamic>;

List<T> listOf<T>(Object? value, T Function(Json) build) =>
    [for (final item in (value as List? ?? const [])) build(item as Json)];

class Enrollment {
  Enrollment(Json j)
      : slug = j['technologyId'] as String,
        name = j['technologyName'] as String,
        domain = j['domainName'] as String? ?? '',
        progressPct = j['progressPct'] as int? ?? 0,
        lessonsDone = j['lessonsDone'] as int? ?? 0,
        lessonCount = j['lessonCount'] as int? ?? 0,
        currentTopic = j['currentTopic'] as String? ?? '',
        nextId = j['nextLessonId'] as String? ?? '',
        nextTitle = j['nextLessonTitle'] as String? ?? '',
        nextIsQuiz = j['nextKind'] == 'quiz',
        quizAvg = j['quizAvg'] as int? ?? 0,
        estFinish = j['estFinish'] as String? ?? '';

  final String slug, name, domain, currentTopic, nextId, nextTitle, estFinish;
  final int progressPct, lessonsDone, lessonCount, quizAvg;
  final bool nextIsQuiz;
}

class UpNext {
  UpNext(Json j)
      : id = j['id'] as String,
        title = j['title'] as String,
        subtitle = j['subtitle'] as String? ?? '',
        kind = j['kind'] as String;

  final String id, title, subtitle, kind;
}

class Tip {
  Tip(Json j)
      : id = j['id'] as String,
        title = j['title'] as String,
        body = j['body'] as String? ?? '',
        category = j['category'] as String? ?? 'Tip',
        code = j['code'] as String?,
        technology = j['technology'] as String?,
        lessonId = (j['lesson'] as Json?)?['id'] as String?,
        lessonTitle = (j['lesson'] as Json?)?['title'] as String?,
        saved = j['saved'] == true;

  final String id, title, body, category;
  final String? code, technology, lessonId, lessonTitle;
  final bool saved;
}

class Home {
  Home(Json j)
      : firstName = j['firstName'] as String? ?? '',
        message = j['message'] as String?,
        tracks = listOf(j['tracks'], Enrollment.new),
        upNext = listOf(j['upNext'], UpNext.new),
        streakDays = (j['streak'] as Json)['currentDays'] as int,
        longestStreak = (j['streak'] as Json)['longestDays'] as int,
        weekDone = [for (final d in (j['streak'] as Json)['weekDone'] as List) d as bool],
        readiness = (j['readiness'] as Json)['overall'] as int,
        skillsReadiness = (j['readiness'] as Json)['skills'] as int,
        cvReadiness = (j['readiness'] as Json)['cv'] as int,
        interviewReadiness = (j['readiness'] as Json)['interview'] as int?,
        tip = j['tip'] == null ? null : Tip(j['tip'] as Json),
        articles = [for (final a in j['articles'] as List? ?? const []) a as Json],
        interview = j['interview'] as Json?;

  final String firstName;
  final String? message;
  final List<Enrollment> tracks;
  final List<UpNext> upNext;
  final int streakDays, longestStreak, readiness, skillsReadiness, cvReadiness;
  final int? interviewReadiness;
  final List<bool> weekDone;
  final Tip? tip;
  final List<Json> articles;
  final Json? interview;
}

class Domain {
  Domain(Json j)
      : id = j['id'] as String,
        name = j['name'] as String;

  final String id, name;
}

class Technology {
  Technology(Json j)
      : id = j['id'] as String,
        slug = j['slug'] as String,
        name = j['name'] as String,
        domainId = j['domainId'] as String? ?? '',
        subtitle = j['subtitle'] as String? ?? '',
        description = j['description'] as String? ?? '',
        lessonCount = j['lessonCount'] as int? ?? 0,
        levelLessons = [for (final n in j['levelLessons'] as List? ?? const []) n as int],
        topics = listOf(j['topics'], TopicSummary.new);

  final String id, slug, name, domainId, subtitle, description;
  final int lessonCount;
  final List<int> levelLessons;
  final List<TopicSummary> topics;
}

class TopicSummary {
  TopicSummary(Json j)
      : id = j['id'] as String,
        name = j['name'] as String,
        order = j['order'] as int,
        lessonCount = j['lessonCount'] as int,
        lessonsDone = j['lessonsDone'] as int? ?? 0,
        status = j['status'] as String;

  final String id, name, status;
  final int order, lessonCount, lessonsDone;
}

class LevelInfo {
  LevelInfo(Json j)
      : level = j['level'] as String,
        description = j['description'] as String?,
        weeks = (j['estimatedWeeks'] as num?)?.toInt(),
        topics = j['publishedTopics'] as int? ?? 0;

  final String level;
  final String? description;
  final int? weeks;
  final int topics;
}

class TechnologyDetail {
  TechnologyDetail(Json j)
      : technology = Technology(j['technology'] as Json),
        enrolledLevel = j['enrolledLevel'] as String?,
        levels = listOf(j['levels'], LevelInfo.new);

  final Technology technology;
  final String? enrolledLevel;
  final List<LevelInfo> levels;
}

class LessonSummary {
  LessonSummary(Json j)
      : id = j['id'] as String,
        title = j['title'] as String,
        order = j['order'] as int,
        durationMin = (j['durationMin'] as num?)?.toInt() ?? 0,
        completed = j['status'] == 'completed';

  final String id, title;
  final int order, durationMin;
  final bool completed;
}

class QuizSummary {
  QuizSummary(Json j)
      : id = j['id'] as String,
        questions = j['questionCount'] as int,
        passMark = j['passMark'] as int,
        unlocked = j['unlocked'] == true;

  final String id;
  final int questions, passMark;
  final bool unlocked;
}

class Topic {
  Topic(Json j)
      : lessons = listOf(j['lessons'], LessonSummary.new),
        quiz = j['quiz'] == null ? null : QuizSummary(j['quiz'] as Json),
        quizPassed = j['quizPassed'] == true;

  final List<LessonSummary> lessons;
  final QuizSummary? quiz;
  final bool quizPassed;
}

class Block {
  Block(Json j)
      : type = j['type'] as String,
        data = j['data'] as Json? ?? const {};

  final String type;
  final Json data;

  String text(String key) {
    final v = data[key];
    return v is String ? v : '';
  }
}

class Lesson {
  Lesson(Json j)
      : this._(j['lesson'] as Json, listOf(j['siblings'], LessonSummary.new),
            j['quiz'] == null ? null : QuizSummary(j['quiz'] as Json));

  Lesson._(Json l, this.siblings, this.quiz)
      : id = l['id'] as String,
        title = l['title'] as String,
        topicName = l['topicName'] as String? ?? '',
        technologyName = l['technologyName'] as String? ?? '',
        readingMin = l['readingMin'] as int? ?? 1,
        exerciseMin = l['exerciseMin'] as int? ?? 0,
        completed = l['status'] == 'completed',
        tutorEnabled = l['tutorEnabled'] == true,
        blocks = listOf(l['blocks'], Block.new),
        faqs = [for (final f in l['faqs'] as List? ?? const []) f as Json];

  final String id, title, topicName, technologyName;
  final int readingMin, exerciseMin;
  final bool completed, tutorEnabled;
  final List<Block> blocks;
  final List<Json> faqs;
  final List<LessonSummary> siblings;
  final QuizSummary? quiz;
}

class SearchHit {
  SearchHit(Json j)
      : kind = j['kind'] as String,
        id = j['id'] as String,
        title = j['title'] as String,
        subtitle = j['subtitle'] as String? ?? '',
        slug = j['slug'] as String? ?? '';

  final String kind, id, title, subtitle, slug;
}

const trackLabels = {'junior': 'Fresh / Junior', 'mid': 'Mid', 'senior': 'Senior'};

/// Shown on a level until an editor writes its own description (as on the website).
const trackBlurbs = {
  'junior': 'Start from the basics and build your first real apps, one small step at a time.',
  'mid': 'Go beyond the basics: app structure, state at scale, testing and shipping to production.',
  'senior': 'Lead the work: architecture, performance, security and the decisions behind them.',
};
