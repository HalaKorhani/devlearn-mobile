import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/data/learning_repository.dart';
import '../../lesson/presentation/block_view.dart';
import '../data/quiz_repository.dart';
import '../domain/quiz.dart';

/// One attempt of a topic quiz. The server picks the questions and grades each answer when it is checked; leaving and
/// coming back resumes the same attempt.
class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends ConsumerState<QuizScreen> {
  QuizInfo? _info;
  Attempt? _attempt;
  String? _loadError;

  int _index = 0;
  String? _selected;
  bool _busy = false;
  String? _error;
  final _flagged = <String>{};

  Timer? _timer;
  DateTime? _deadline;
  int? _left;
  bool _finishing = false;

  QuizRepository get _repo => ref.read(quizRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final info = await _repo.info(widget.id);
      if (!mounted) return;
      setState(() => _info = info);
      if (!info.unlocked) return;
      final attempt = await _repo.start(widget.id);
      if (!mounted) return;
      setState(() {
        _attempt = attempt;
        _index = attempt.firstOpen;
      });
      _startClock(attempt.secondsLeft);
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  /// Counts down to a fixed moment, so time spent with the app in the background still counts.
  void _startClock(int? seconds) {
    if (seconds == null) return;
    _deadline = DateTime.now().add(Duration(seconds: seconds));
    _left = seconds;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final left = (_deadline!.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      if (mounted) setState(() => _left = left < 0 ? 0 : left);
      if (left <= 0) {
        _timer?.cancel();
        _finish();
      }
    });
  }

  Future<void> _check(Question question) async {
    if (_selected == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final verdict = await _repo.answer(_attempt!.id, question.id, _selected!);
      if (mounted) setState(() => question.verdict = verdict);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish() async {
    if (_finishing || _attempt == null) return;
    _finishing = true;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _repo.finish(_attempt!.id);
      if (!mounted) return;
      _timer?.cancel();
      // a passed quiz opens the next topic and counts on Home
      ref
        ..invalidate(homeProvider)
        ..invalidate(topicProvider)
        ..invalidate(technologyProvider)
        ..invalidate(quizResultProvider(widget.id))
        ..invalidate(leaderboardProvider(widget.id));
      context.pushReplacement(Routes.quizResult(widget.id));
    } on ApiException catch (e) {
      _finishing = false;
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    }
  }

  void _goTo(int index) => setState(() {
        _index = index.clamp(0, _attempt!.questions.length - 1);
        _selected = null;
        _error = null;
      });

  Future<void> _confirmExit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave the quiz?'),
        content: const Text('Your checked answers are kept and you can continue later. A time limit keeps running.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    if (leave == true && mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final attempt = _attempt;
    final running = attempt != null && attempt.questions.isNotEmpty;
    return PopScope(
      canPop: !running,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(running ? 'Question ${_index + 1} of ${attempt.questions.length}' : 'Quiz'),
          actions: [
            if (_left != null)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(
                  child: Semantics(
                    label: 'Time left',
                    child: Text(
                      formatTime(_left),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _left! <= 30 ? Theme.of(context).colorScheme.error : null,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: _body(context),
        bottomNavigationBar: running ? _buttons(attempt) : null,
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loadError != null) return ErrorView(message: _loadError!, onRetry: _load);
    if (_info != null && !_info!.unlocked) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Finish the lessons first.\nThis quiz opens once you have completed every lesson in its topic.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final attempt = _attempt;
    if (attempt == null) return const Center(child: CircularProgressIndicator());
    if (attempt.questions.isEmpty) {
      return const Center(child: Text('This quiz has no questions yet. Check back soon.'));
    }

    final theme = Theme.of(context);
    final question = attempt.questions[_index];
    final verdict = question.verdict;
    const good = Color(0xFF1F8A63);

    return PageList(
      key: ValueKey(question.id), // each question starts at the top
      children: [
        LinearProgressIndicator(value: (_index + 1) / attempt.questions.length),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(question.prompt, style: theme.textTheme.titleMedium)),
            IconButton(
              tooltip: _flagged.contains(question.id) ? 'Remove flag' : 'Flag this question',
              icon: Icon(_flagged.contains(question.id) ? Icons.flag : Icons.outlined_flag),
              onPressed: () => setState(() {
                if (!_flagged.remove(question.id)) _flagged.add(question.id);
              }),
            ),
          ],
        ),
        if (question.code != null) ...[const SizedBox(height: 12), CodeView(question.code!)],
        const SizedBox(height: 12),
        for (final option in question.options)
          _OptionTile(
            option: option,
            selected: (verdict?.optionId ?? _selected) == option.id,
            correct: verdict?.correctOptionId == option.id,
            wrong: verdict != null && verdict.optionId == option.id && !verdict.isCorrect,
            onTap: verdict != null || _busy ? null : () => setState(() => _selected = option.id),
          ),
        if (verdict != null)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: (verdict.isCorrect ? good : theme.colorScheme.error).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(verdict.isCorrect ? 'Correct' : 'Not quite', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(verdict.explanation),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Messages(error: _error),
      ],
    );
  }

  Widget _buttons(Attempt attempt) {
    final question = attempt.questions[_index];
    final answered = question.verdict != null;
    final last = _index == attempt.questions.length - 1;
    final open = attempt.questions.where((q) => q.verdict == null).length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (answered && last && open > 0) Text('$open unanswered. They count as wrong.'),
            Row(
              children: [
                IconButton.outlined(
                  tooltip: 'Previous question',
                  onPressed: _index == 0 || _busy ? null : () => _goTo(_index - 1),
                  icon: const Icon(Icons.chevron_left),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy || (!answered && _selected == null)
                        ? null
                        : () => !answered
                            ? _check(question)
                            : last
                                ? _finish()
                                : _goTo(_index + 1),
                    child: Text(_busy
                        ? (answered ? 'Finishing…' : 'Checking…')
                        : !answered
                            ? 'Check answer'
                            : last
                                ? 'Finish quiz'
                                : 'Next question'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: 'Skip to the next question',
                  onPressed: last || _busy ? null : () => _goTo(_index + 1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.option,
    required this.selected,
    required this.correct,
    required this.wrong,
    required this.onTap,
  });

  final Option option;
  final bool selected, correct, wrong;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = correct
        ? const Color(0xFF1F8A63)
        : wrong
            ? scheme.error
            : selected
                ? scheme.primary
                : scheme.outlineVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: color, width: selected || correct ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            onTap: onTap,
            leading: Icon(
              correct
                  ? Icons.check_circle
                  : wrong
                      ? Icons.cancel
                      : selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
              color: correct || wrong || selected ? color : null,
            ),
            title: Text(option.text),
          ),
        ),
      ),
    );
  }
}
