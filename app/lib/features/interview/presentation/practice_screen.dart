import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/domain/models.dart';
import '../../lesson/presentation/block_view.dart';
import '../data/interview_repository.dart';
import '../domain/voice.dart';
import 'voice_widgets.dart';

enum _Stage { loading, preparing, review, practice, summary }

/// The answer just given to a question, and how its scoring went.
class _Given {
  _Given(this.answerId, this.text, {this.delivery});

  final String answerId, text;

  /// How it sounded, when it was spoken.
  final Json? delivery;
  Json? score;
  String? scoreError;
  String? rating;
}

/// One practice run: review first, then the questions one at a time (answer, see the AI score and why, compare), then a
/// summary. A mock interview keeps the scores and strong answers until the end, like a real interview.
/// With [planId] it practises the plan's most likely questions instead of a session.
class PracticeScreen extends ConsumerStatefulWidget {
  const PracticeScreen({super.key, this.sessionId, this.planId, this.speak = false}) : assert((sessionId == null) != (planId == null));

  final String? sessionId, planId;

  /// Starts with answering out loud instead of typing.
  final bool speak;

  @override
  ConsumerState<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends ConsumerState<PracticeScreen> with SubmitState {
  _Stage _stage = _Stage.loading;
  Json? _session;
  List<Json> _questions = [];
  List<Json> _lessons = [];
  String _title = 'Practice';
  String? _loadError;

  int _index = 0;
  final _given = <String, _Given>{};
  final _answer = TextEditingController();
  DateTime _started = DateTime.now();
  late bool _speak = widget.speak;
  VoiceAccess _voice = const VoiceAccess();
  String? _planId;

  InterviewRepository get _repo => ref.read(interviewRepositoryProvider);
  bool get _mock => _session?['kind'] == 'mock';

  @override
  void initState() {
    super.initState();
    _load();
    // typing works without it, so a failure only hides the voice choices
    _repo.voice().then((v) {
      if (mounted) setState(() => _voice = v);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _stage = _Stage.loading;
      _loadError = null;
    });
    try {
      if (widget.planId != null) {
        final top = await _repo.top(widget.planId!);
        if (!mounted) return;
        setState(() {
          _title = top['title'] as String;
          _questions = listOf(top['questions'], (j) => j);
          _stage = _Stage.practice;
        });
        return;
      }
      var view = await _repo.session(widget.sessionId!);
      if (!mounted) return;
      if ((view['session'] as Json)['questionsReady'] != true) {
        // the first opening: the server writes this session's questions
        setState(() => _stage = _Stage.preparing);
        await _repo.prepare(widget.sessionId!);
        view = await _repo.session(widget.sessionId!);
        if (!mounted) return;
      }
      setState(() {
        _session = view['session'] as Json;
        _planId = view['planId'] as String?;
        _questions = listOf(view['questions'], (j) => j);
        _lessons = listOf(view['lessons'], (j) => j);
        _title = _session!['kindText'] as String;
        final hasReview = !_mock && ((_session!['keyPoints'] as List).isNotEmpty || _lessons.isNotEmpty);
        _stage = hasReview ? _Stage.review : _Stage.practice;
        _started = DateTime.now();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  void _save(Json question) {
    final text = _answer.text.trim();
    if (text.isEmpty) {
      setState(() => error = 'Write your answer first.');
      return;
    }
    _keep(question, text, DateTime.now().difference(_started).inSeconds.clamp(0, 3600));
  }

  void _keep(Json question, String text, int seconds, {Json? delivery}) => submit(() async {
        final id = await _repo.answer(question['id'] as String, text, seconds, delivery: delivery);
        if (!mounted) return;
        final given = _Given(id, text, delivery: delivery);
        setState(() => _given[question['id'] as String] = given);
        _score(given);
        if (_mock) _goNext();
      });

  /// Scored in the background; a mock interview goes on meanwhile.
  Future<void> _score(_Given given) async {
    setState(() => given.scoreError = null);
    try {
      final score = await _repo.score(given.answerId);
      if (mounted) setState(() => given.score = score);
    } on ApiException catch (e) {
      if (mounted) setState(() => given.scoreError = '${e.message} You can rate this answer yourself.');
    }
  }

  Future<void> _rate(_Given given, String rating) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _repo.rate(given.answerId, rating);
      if (mounted) setState(() => given.rating = rating);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _goNext() => setState(() {
        error = null;
        _answer.clear();
        _started = DateTime.now();
        if (_index + 1 < _questions.length) {
          _index++;
        } else {
          _stage = _Stage.summary;
        }
      });

  void _tryAgain(String questionId) => setState(() {
        _given.remove(questionId);
        _answer.clear();
        _started = DateTime.now();
      });

  void _finish() => submit(() async {
        final session = _session;
        if (session != null && session['status'] != 'done') await _repo.finish(session['id'] as String);
        if (!mounted) return;
        ref.invalidate(interviewsProvider);
        context.canPop() ? context.pop() : context.go(Routes.interview);
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(_title),
          actions: [
            if (_voice.interview && _planId != null && _given.isEmpty && _questions.isNotEmpty && _stage != _Stage.summary)
              IconButton(
                tooltip: 'Do it as a voice interview',
                icon: const Icon(Icons.record_voice_over_outlined),
                onPressed: () => context.pushReplacement(Routes.interviewVoice(_planId!, sessionId: widget.sessionId)),
              ),
          ],
        ),
        body: _loadError != null
            ? ErrorView(message: _loadError!, onRetry: _load)
            : switch (_stage) {
                _Stage.loading => const Center(child: CircularProgressIndicator()),
                _Stage.preparing => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 16),
                          Text(
                            'Writing the questions for this job and this session. It takes up to a minute.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                _Stage.review => PageList(key: const ValueKey('review'), children: _review()),
                _Stage.practice => _questions.isEmpty
                    ? const Center(child: Text('This session has no questions.'))
                    : PageList(key: ValueKey('q$_index'), children: _practice(_questions[_index])),
                _Stage.summary => PageList(key: const ValueKey('summary'), children: _summary()),
              },
      );

  List<Widget> _review() => [
        const Text('Read these first, then practise the questions.'),
        for (final point in listOf(_session!['keyPoints'], (j) => j)) ...[
          SectionTitle(point['name'] as String),
          for (final p in point['points'] as List) _bullet('$p'),
        ],
        if (_lessons.isNotEmpty) ...[
          const SectionTitle('Lessons that help'),
          for (final l in _lessons)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.menu_book_outlined),
              title: Text('${l['title']}'),
              subtitle: Text('${l['durationMin']} min'),
              onTap: () => context.push(Routes.lesson(l['id'] as String)),
            ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => setState(() {
            _stage = _Stage.practice;
            _started = DateTime.now();
          }),
          child: const Text('Start the questions'),
        ),
      ];

  Widget _bullet(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [const Text('•  '), Expanded(child: Text(text))],
        ),
      );

  List<Widget> _practice(Json q) {
    final theme = Theme.of(context);
    final given = _given[q['id']];
    final code = q['codeSnippet'] as String?;
    final why = q['why'] as String? ?? '';
    final previous = listOf(q['answers'], (j) => j);
    final last = _index == _questions.length - 1;
    return [
      LinearProgressIndicator(value: (_index + 1) / _questions.length),
      const SizedBox(height: 8),
      Text('Question ${_index + 1} of ${_questions.length} · ${q['kindText']} · ${q['difficulty']}'),
      const SizedBox(height: 8),
      Text('${q['prompt']}', style: theme.textTheme.titleMedium),
      if (code != null) ...[const SizedBox(height: 8), CodeView(code)],
      if (why.isNotEmpty && !_mock) ...[const SizedBox(height: 8), Text('Why they ask: $why')],
      if (previous.isNotEmpty && given == null && !_mock) ...[
        const SizedBox(height: 8),
        Text(previous.first['aiScore'] == null
            ? 'You answered this before.'
            : 'Last time: ${previous.first['aiScore']}/100 · ${previous.first['band']}'),
      ],
      const SizedBox(height: 12),
      if (given == null) ...[
        if (_voice.allowed) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, icon: Icon(Icons.keyboard_outlined), label: Text('Type')),
              ButtonSegment(value: true, icon: Icon(Icons.mic_none), label: Text('Speak')),
            ],
            selected: {_speak},
            showSelectedIcon: false,
            onSelectionChanged: busy ? null : (v) => setState(() => _speak = v.first),
          ),
          const SizedBox(height: 16),
        ],
        if (_voice.allowed && _speak) ...[
          SpeakPanel(
            key: ValueKey('speak${q['id']}'),
            question: q,
            leftSec: _voice.leftSec,
            saving: busy,
            onAnswer: (text, seconds, delivery, left) {
              _voice = VoiceAccess(allowed: true, interview: _voice.interview, leftSec: left);
              _keep(q, text, seconds, delivery: delivery);
            },
          ),
          Messages(error: error),
        ] else ...[
        TextField(
          controller: _answer,
          minLines: 5,
          maxLines: 12,
          maxLength: 8000,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Your answer',
            alignLabelWithHint: true,
            helperText: 'Aim for about ${((q['answerSec'] as int? ?? 120) / 60).round()} min',
          ),
        ),
        Messages(error: error),
        SubmitButton(label: 'Save my answer', busy: busy, onPressed: () => _save(q)),
        ],
        TextButton(onPressed: busy ? null : _goNext, child: Text(last ? 'Skip to the summary' : 'Skip this question')),
      ] else ...[
        ..._feedback(given),
        if (given.delivery case final delivery?) ...[
          const SectionTitle('How you sounded'),
          DeliveryStats(delivery),
          for (final tip in strings(delivery['tips'])) Padding(padding: const EdgeInsets.only(top: 8), child: _bullet(tip)),
        ],
        ..._strongAnswer(q),
        const SizedBox(height: 12),
        FilledButton(onPressed: _goNext, child: Text(last ? 'See the summary' : 'Next question')),
        TextButton(onPressed: () => _tryAgain(q['id'] as String), child: const Text('Try again')),
      ],
    ];
  }

  List<Widget> _feedback(_Given given) {
    final theme = Theme.of(context);
    final score = given.score;
    final feedback = score?['feedback'] as Json?;
    if (given.scoreError != null) {
      return [
        Messages(error: given.scoreError),
        Wrap(
          spacing: 8,
          children: [
            for (final r in const {'nailed': 'Nailed it', 'partly': 'Partly', 'practice': 'Needs practice'}.entries)
              ChoiceChip(label: Text(r.value), selected: given.rating == r.key, onSelected: (_) => _rate(given, r.key)),
          ],
        ),
        TextButton(onPressed: () => _score(given), child: const Text('Try scoring again')),
      ];
    }
    if (score == null) return const [LinearProgressIndicator(), SizedBox(height: 8), Text('Scoring your answer…')];
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${score['score']}/100 · ${score['band']}', style: theme.textTheme.titleLarge),
              if (feedback != null) ...[
                const SizedBox(height: 8),
                Text('${feedback['verdict']}'),
                for (final s in feedback['strengths'] as List) _bullet('Good: $s'),
                for (final s in feedback['missing'] as List) _bullet('Missing: $s'),
                if ((feedback['tip'] as String).isNotEmpty) Text('Tip: ${feedback['tip']}'),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _strongAnswer(Json q) {
    final outline = strings(q['outline']);
    final mistakes = strings(q['mistakes']);
    final followUps = strings(q['followUps']);
    final star = q['star'] as Json?;
    Widget section(String title, List<String> items) => Card(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            shape: const Border(),
            title: Text(title),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [for (final i in items) _bullet(i)],
          ),
        );
    return [
      const SizedBox(height: 8),
      if (outline.isNotEmpty) section('What a strong answer covers', outline),
      if (star != null)
        section('STAR example', [
          'Situation: ${star['situation']}',
          'Task: ${star['task']}',
          'Action: ${star['action']}',
          'Result: ${star['result']}',
        ]),
      if (mistakes.isNotEmpty) section('Common mistakes', mistakes),
      if (followUps.isNotEmpty) section('Follow-up questions', followUps),
    ];
  }

  List<Widget> _summary() {
    final scores = [for (final g in _given.values) if (g.score != null) g.score!['score'] as int];
    final session = _session;
    return [
      Text(
        'You answered ${_given.length} of ${_questions.length} questions.',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (scores.isNotEmpty) Text('Average score: ${(scores.reduce((a, b) => a + b) / scores.length).round()}/100'),
      const SizedBox(height: 12),
      for (var i = 0; i < _questions.length; i++)
        Card(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            shape: const Border(),
            title: Text('${i + 1}. ${_questions[i]['prompt']}'),
            subtitle: Text(switch (_given[_questions[i]['id']]) {
              null => 'Not answered',
              _Given(score: final s?) => '${s['score']}/100 · ${s['band']}',
              _Given(scoreError: != null) => 'Not scored',
              _ => 'Scoring…',
            }),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              if (_given[_questions[i]['id']] case final given?) ...[
                Text('Your answer: ${given.text}'),
                ..._feedback(given),
              ],
              ..._strongAnswer(_questions[i]),
            ],
          ),
        ),
      const SizedBox(height: 12),
      Messages(error: error),
      SubmitButton(
        label: session != null && session['status'] != 'done' ? 'Finish session' : 'Back to my plan',
        busy: busy,
        onPressed: _finish,
      ),
    ];
  }
}
