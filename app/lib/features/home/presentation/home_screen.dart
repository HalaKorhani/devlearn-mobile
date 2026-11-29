import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../learning/data/learning_repository.dart';
import '../../learning/domain/models.dart';
import '../../lesson/presentation/block_view.dart';

/// Quizzes come in the next phase.
void quizComingSoon(BuildContext context) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(const SnackBar(content: Text('Quizzes are coming to the app next. Take it on the website for now.')));

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('DevLearn')),
      body: AsyncView<Home>(
        value: home,
        onRetry: () => ref.invalidate(homeProvider),
        builder: (data) => PageList(
          onRefresh: () => ref.refresh(homeProvider.future),
          children: _sections(context, data),
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, Home home) {
    final theme = Theme.of(context);
    final greeting = Text('Hi ${home.firstName}', style: theme.textTheme.headlineSmall);
    if (home.tracks.isEmpty) {
      return [
        greeting,
        const SizedBox(height: 24),
        const Icon(Icons.map_outlined, size: 56),
        const SizedBox(height: 12),
        const Text('You have no track yet. Pick a technology to start learning.', textAlign: TextAlign.center),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => context.go(Routes.tracks), child: const Text('Browse tracks')),
      ];
    }
    final active = home.tracks.first;
    return [
      greeting,
      if (home.message != null) ...[const SizedBox(height: 4), Text(home.message!)],
      const SizedBox(height: 16),
      if (active.nextId.isNotEmpty) _ContinueCard(active),
      if (home.upNext.isNotEmpty) ...[
        const SectionTitle('Up next'),
        Card(child: Column(children: [for (final item in home.upNext) _UpNextTile(item)])),
      ],
      if (home.interview != null) ...[const SectionTitle('Your interview'), _InterviewCard(home.interview!)],
      const SectionTitle('Streak'),
      _StreakCard(home),
      const SectionTitle('Job readiness'),
      _ReadinessCard(home),
      if (home.tip != null) ...[const SectionTitle('Did you know'), TipCard(home.tip!)],
      if (home.tracks.length > 1) ...[
        const SectionTitle('Your other tracks'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final t in home.tracks.skip(1))
              ListTile(
                title: Text(t.name),
                subtitle: Text('${t.lessonsDone} of ${t.lessonCount} lessons · ${t.progressPct}%'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(Routes.track(t.slug)),
              ),
          ]),
        ),
      ],
      if (home.articles.isNotEmpty) ...[
        const SectionTitle('Articles'),
        Card(
          child: Column(children: [
            for (final a in home.articles)
              ListTile(
                title: Text(a['title'] as String),
                subtitle: Text('${a['category']} · ${a['readMin']} min'),
              ),
          ]),
        ),
      ],
    ];
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard(this.track);

  final Enrollment track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${track.name} · ${track.currentTopic}', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(track.nextTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: track.progressPct / 100, minHeight: 8, borderRadius: BorderRadius.circular(4)),
            const SizedBox(height: 8),
            Text('${track.progressPct}% · ${track.lessonsDone} of ${track.lessonCount} lessons'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () =>
                  track.nextIsQuiz ? quizComingSoon(context) : context.push(Routes.lesson(track.nextId)),
              child: Text(track.nextIsQuiz ? 'Topic quiz' : 'Continue'),
            ),
            TextButton(onPressed: () => context.push(Routes.track(track.slug)), child: const Text('See the track')),
          ],
        ),
      ),
    );
  }
}

class _UpNextTile extends StatelessWidget {
  const _UpNextTile(this.item);

  final UpNext item;

  @override
  Widget build(BuildContext context) {
    final locked = item.kind == 'locked';
    return ListTile(
      enabled: !locked,
      leading: Icon(locked
          ? Icons.lock_outline
          : item.kind == 'quiz'
              ? Icons.quiz_outlined
              : Icons.menu_book_outlined),
      title: Text(item.title),
      subtitle: Text(item.subtitle),
      onTap: locked
          ? null
          : () => item.kind == 'quiz' ? quizComingSoon(context) : context.push(Routes.lesson(item.id)),
    );
  }
}

class _StreakCard extends StatelessWidget {
  const _StreakCard(this.home);

  final Home home;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${home.streakDays} day${home.streakDays == 1 ? '' : 's'}', style: theme.textTheme.titleLarge),
            Text('Longest: ${home.longestStreak}'),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 7; i++)
                  Semantics(
                    label: '${days[i]} ${home.weekDone[i] ? 'studied' : 'not studied'}',
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor:
                          home.weekDone[i] ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
                      child: Text(
                        days[i],
                        style: TextStyle(color: home.weekDone[i] ? theme.colorScheme.onPrimary : null, fontSize: 12),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadinessCard extends StatelessWidget {
  const _ReadinessCard(this.home);

  final Home home;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${home.readiness}%', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              _bar('Skills', home.skillsReadiness),
              _bar('CV', home.cvReadiness),
              if (home.interviewReadiness != null) _bar('Interview', home.interviewReadiness!),
            ],
          ),
        ),
      );

  Widget _bar(String label, int value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(width: 76, child: Text(label)),
            Expanded(child: LinearProgressIndicator(value: value / 100, borderRadius: BorderRadius.circular(3))),
            SizedBox(width: 44, child: Text('$value%', textAlign: TextAlign.end)),
          ],
        ),
      );
}

class _InterviewCard extends StatelessWidget {
  const _InterviewCard(this.plan);

  final Json plan;

  @override
  Widget build(BuildContext context) {
    final when = DateTime.parse(plan['interviewAt'] as String).toLocal();
    final title = [plan['jobTitle'], plan['company']].where((s) => (s as String).isNotEmpty).join(' · ');
    final date = MaterialLocalizations.of(context).formatMediumDate(when);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.event_outlined),
        title: Text(title.isEmpty ? 'Interview' : title),
        subtitle: Text('$date. Practice on the website for now.'),
      ),
    );
  }
}

class TipCard extends ConsumerStatefulWidget {
  const TipCard(this.tip, {super.key});

  final Tip tip;

  @override
  ConsumerState<TipCard> createState() => _TipCardState();
}

class _TipCardState extends ConsumerState<TipCard> {
  late bool _saved = widget.tip.saved;
  bool _busy = false;

  Future<void> _toggle() async {
    final next = !_saved;
    final messenger = ScaffoldMessenger.of(context);
    // flip at once; flip back if the save fails
    setState(() {
      _saved = next;
      _busy = true;
    });
    try {
      await ref.read(learningRepositoryProvider).saveTip(widget.tip.id, next);
    } on ApiException catch (e) {
      if (mounted) setState(() => _saved = !next);
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tip = widget.tip;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text([tip.technology, tip.category].nonNulls.join(' · '), style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(tip.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(tip.body),
            if (tip.code != null) ...[const SizedBox(height: 8), CodeView(tip.code!)],
            Wrap(
              children: [
                if (tip.lessonId != null)
                  TextButton(
                    onPressed: () => context.push(Routes.lesson(tip.lessonId!)),
                    child: Text('Learn more: ${tip.lessonTitle}'),
                  ),
                TextButton.icon(
                  onPressed: _busy ? null : _toggle,
                  icon: Icon(_saved ? Icons.bookmark : Icons.bookmark_border),
                  label: Text(_saved ? 'Saved' : 'Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
