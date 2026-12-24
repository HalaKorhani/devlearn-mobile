import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/plum.dart';
import '../../learning/data/learning_repository.dart';
import '../../learning/domain/models.dart';
import '../data/quiz_repository.dart';
import '../domain/quiz.dart';

class ResultScreen extends ConsumerStatefulWidget {
  const ResultScreen({super.key, required this.quizId});

  final String quizId;

  @override
  ConsumerState<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends ConsumerState<ResultScreen> {
  bool _showAll = false;

  String get _id => widget.quizId;

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(quizResultProvider(_id));
    final r = result.valueOrNull;
    return Scaffold(
      appBar: plumAppBar(context, title: const Text('Result')),
      body: AsyncView<QuizResult>(
        value: result,
        onRetry: () => ref.invalidate(quizResultProvider(_id)),
        builder: (r) => PageList(
          onRefresh: () {
            ref.invalidate(leaderboardProvider(_id));
            return ref.refresh(quizResultProvider(_id).future);
          },
          header: _header(context, r),
          children: _sections(context, r, r.passed ? _next(r) : null),
        ),
      ),
      bottomNavigationBar: r == null ? null : _actions(context, r, r.passed ? _next(r) : null),
    );
  }

  /// The learner's next step in this quiz's track, once Home has reloaded.
  Enrollment? _next(QuizResult r) {
    final home = ref.watch(homeProvider);
    if (home.isLoading) return null; // what it holds was read before the quiz was finished
    final tracks = home.valueOrNull?.tracks ?? const <Enrollment>[];
    return tracks.where((t) => t.slug == r.trackSlug && t.nextId.isNotEmpty).firstOrNull;
  }

  Widget _header(BuildContext context, QuizResult r) {
    final theme = Theme.of(context);
    return PlumHeader(
      child: Column(
        children: [
          Text(r.title, textAlign: TextAlign.center, style: const TextStyle(color: onPlumSoft)),
          Text(
            '${r.scorePct}%',
            style: theme.textTheme.displayLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          Text(
            r.passed ? 'Passed' : 'Not passed yet. You need ${r.passMark}%.',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            '${r.correct} correct, ${r.wrong} wrong${r.durationSec == null ? '' : ', in ${formatTime(r.durationSec)}'}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: onPlumSoft),
          ),
        ],
      ),
    );
  }

  List<Widget> _sections(BuildContext context, QuizResult r, Enrollment? next) {
    final numbered = [for (final (i, item) in r.review.indexed) (i + 1, item)];
    final wrong = numbered.where((e) => e.$2['correct'] != true).toList();
    final shown = _showAll ? numbered : wrong;
    return [
      if (next != null)
        Card(
          child: ListTile(
            leading: Icon(next.nextIsQuiz ? Icons.quiz_outlined : Icons.lock_open_outlined),
            title: Text(next.nextTitle),
            subtitle: Text(next.currentTopic.isEmpty ? 'Up next' : 'Up next in ${next.currentTopic}'),
          ),
        ),
      if (r.skills.isNotEmpty) ...[
        const SectionTitle('Skills unlocked'),
        Wrap(spacing: 8, children: [for (final s in r.skills) Chip(label: Text(s))]),
      ],
      if (r.review.isNotEmpty) ...[
        SectionTitle(_showAll ? 'All answers' : 'Worth another look'),
        if (shown.isEmpty) const Text('Nothing here: every answer was right.'),
        for (final (number, item) in shown)
          Padding(
            key: ValueKey(number),
            padding: const EdgeInsets.only(bottom: 8),
            child: _ReviewCard(number, item),
          ),
        if (wrong.length < r.review.length)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(_showAll ? 'Show only wrong answers' : 'See all ${r.review.length} answers'),
            ),
          ),
      ],
      const SectionTitle('Rankings'),
      _Leaderboard(_id),
    ];
  }

  Widget _actions(BuildContext context, QuizResult r, Enrollment? next) {
    void again() => context.pushReplacement(Routes.quiz(_id));
    void track() => r.trackSlug == null ? context.go(Routes.home) : context.pushReplacement(Routes.track(r.trackSlug!));
    final trackLabel = r.trackSlug == null ? 'Back to Home' : 'Back to the track';
    return BottomActions(children: [
      if (!r.passed)
        FilledButton(onPressed: again, child: const Text('Try again'))
      else if (next != null)
        FilledButton(
          onPressed: () => context.pushReplacement(next.nextIsQuiz ? Routes.quiz(next.nextId) : Routes.lesson(next.nextId)),
          child: Text(next.currentTopic.isEmpty ? 'Continue' : 'Continue with ${next.currentTopic}'),
        )
      else
        FilledButton(onPressed: track, child: Text(trackLabel)),
      const SizedBox(height: 8),
      if (!r.passed)
        OutlinedButton(onPressed: track, child: Text(trackLabel))
      else
        OutlinedButton(onPressed: again, child: const Text('Take it again')),
    ]);
  }
}

/// The learner's place; the full table opens on a tap.
class _Leaderboard extends ConsumerWidget {
  const _Leaderboard(this.quizId);

  final String quizId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(leaderboardProvider(quizId)).when(
        loading: () => const LinearProgressIndicator(),
        error: (_, _) => ListTile(
          title: const Text('Could not load the rankings.'),
          trailing: const Icon(Icons.refresh),
          onTap: () => ref.invalidate(leaderboardProvider(quizId)),
        ),
        data: (board) {
          final rows = listOf(board['top'], (j) => j);
          final hidden = (board['me'] as Json?)?['hidden'] == true;
          if (rows.isEmpty && !hidden) return Card(child: ListTile(title: Text(rankHeadline(board))));
          return Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              shape: const Border(),
              title: Text(rankHeadline(board)),
              children: [
                for (final row in rows)
                  ListTile(
                    dense: true,
                    selected: row['me'] == true,
                    leading: Text('#${row['rank']}'),
                    title: Text(row['me'] == true ? '${row['name']} (you)' : '${row['name']}'),
                    trailing: Text('${row['score_pct']}% · ${formatTime((row['duration_sec'] as num?)?.toInt())}'),
                  ),
                if (hidden)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('You are hidden from rankings. Change it in Profile > Edit profile.'),
                  ),
              ],
            ),
          );
        },
      );
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard(this.number, this.item);

  final int number;
  final Json item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final correct = item['correct'] == true;
    final color = correct ? scheme.success : scheme.error;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(correct ? Icons.check_circle : Icons.cancel, color: color),
        title: Text('$number. ${item['prompt']}'),
        subtitle: Text(correct ? 'Correct' : 'Wrong', style: TextStyle(color: color, fontWeight: FontWeight.w700)),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text('Your answer: ${item['chosen'] ?? 'not answered'}'),
          if (!correct && item['answer'] != null) Text('Correct answer: ${item['answer']}'),
          if (item['explanation'] != null) ...[const SizedBox(height: 8), Text('${item['explanation']}')],
        ],
      ),
    );
  }
}
