import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../learning/domain/models.dart';
import '../data/quiz_repository.dart';
import '../domain/quiz.dart';

class ResultScreen extends ConsumerWidget {
  const ResultScreen({super.key, required this.quizId});

  final String quizId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(quizResultProvider(quizId));
    return Scaffold(
      appBar: AppBar(title: const Text('Result')),
      body: AsyncView<QuizResult>(
        value: result,
        onRetry: () => ref.invalidate(quizResultProvider(quizId)),
        builder: (r) => PageList(
          onRefresh: () {
            ref.invalidate(leaderboardProvider(quizId));
            return ref.refresh(quizResultProvider(quizId).future);
          },
          children: _sections(context, ref, r),
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, WidgetRef ref, QuizResult r) {
    final theme = Theme.of(context);
    const good = Color(0xFF1F8A63);
    final color = r.passed ? good : theme.colorScheme.error;
    return [
      Text(r.title, textAlign: TextAlign.center),
      const SizedBox(height: 12),
      Text('${r.scorePct}%', textAlign: TextAlign.center, style: theme.textTheme.displayMedium?.copyWith(color: color)),
      Text(
        r.passed ? 'Passed' : 'Not passed yet. You need ${r.passMark}%.',
        textAlign: TextAlign.center,
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      Text('${r.correct} correct · ${r.wrong} wrong · ${formatTime(r.durationSec)}', textAlign: TextAlign.center),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () => r.trackSlug == null ? context.go(Routes.home) : context.pushReplacement(Routes.track(r.trackSlug!)),
        child: const Text('Back to the track'),
      ),
      const SizedBox(height: 8),
      OutlinedButton(onPressed: () => context.pushReplacement(Routes.quiz(quizId)), child: const Text('Take it again')),
      if (r.skills.isNotEmpty) ...[
        const SectionTitle('Skills unlocked'),
        Wrap(spacing: 8, children: [for (final s in r.skills) Chip(label: Text(s))]),
      ],
      const SectionTitle('Rankings'),
      _Leaderboard(quizId),
      const SectionTitle('Review'),
      for (var i = 0; i < r.review.length; i++)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: _ReviewCard(i + 1, r.review[i])),
    ];
  }
}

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
          return Card(
            child: Column(
              children: [
                ListTile(title: Text(rankHeadline(board))),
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
    final correct = item['correct'] == true;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(
          correct ? Icons.check_circle : Icons.cancel,
          color: correct ? const Color(0xFF1F8A63) : Theme.of(context).colorScheme.error,
          semanticLabel: correct ? 'Correct' : 'Wrong',
        ),
        title: Text('$number. ${item['prompt']}'),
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
