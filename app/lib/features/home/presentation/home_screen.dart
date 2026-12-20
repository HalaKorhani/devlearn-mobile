import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/async_view.dart';
import '../../learning/data/learning_repository.dart';
import '../../learning/domain/models.dart';
import '../../lesson/presentation/block_view.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    return Scaffold(
      // no title bar: the greeting below is the page title; this only sets the status bar colors
      appBar: AppBar(toolbarHeight: 0),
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
    final today = MaterialLocalizations.of(context).formatFullDate(DateTime.now());
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(today, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text('Hi ${home.firstName}', style: theme.textTheme.headlineMedium),
        if (home.message != null) ...[const SizedBox(height: 4), Text(home.message!)],
      ],
    );
    if (home.tracks.isEmpty) {
      return [
        header,
        const SizedBox(height: 32),
        Icon(Icons.school_outlined, size: 56, color: theme.colorScheme.primary),
        const SizedBox(height: 12),
        const Text('You have no track yet. Pick a technology to start learning.', textAlign: TextAlign.center),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => context.go(Routes.tracks), child: const Text('Browse tracks')),
      ];
    }
    final active = home.tracks.first;
    // the hero already offers the first step, so the list starts after it
    final then = home.upNext.where((i) => i.id != active.nextId).toList();
    return [
      header,
      const SizedBox(height: 16),
      _NextStepCard(active),
      const SizedBox(height: 12),
      _StatChips(home),
      if (then.isNotEmpty) ...[
        const SectionTitle('Up next'),
        Card(clipBehavior: Clip.antiAlias, child: Column(children: [for (final item in then) _UpNextTile(item)])),
      ],
      if (home.tip != null) ...[const SectionTitle('Tip of the day'), TipCard(home.tip!)],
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
      const SizedBox(height: 8),
    ];
  }
}

/// The one thing to do now: the next lesson or quiz of the active track.
class _NextStepCard extends StatelessWidget {
  const _NextStepCard(this.track);

  final Enrollment track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const onHero = Colors.white;
    final soft = onHero.withValues(alpha: 0.85);
    final finished = track.nextId.isEmpty;
    final label = [track.name, if (!finished && track.currentTopic.isNotEmpty) track.currentTopic].join(' · ');
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.plum, AppColors.violet],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: theme.textTheme.labelLarge?.copyWith(color: soft)),
            const SizedBox(height: 6),
            Text(
              finished ? 'Track complete' : track.nextTitle,
              style: theme.textTheme.titleLarge?.copyWith(color: onHero),
            ),
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: track.progressPct / 100,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: onHero,
              backgroundColor: onHero.withValues(alpha: 0.25),
            ),
            const SizedBox(height: 8),
            Text(
              'Track ${track.progressPct}% done · ${track.lessonsDone} of ${track.lessonCount} lessons',
              style: theme.textTheme.bodyMedium?.copyWith(color: soft),
            ),
            const SizedBox(height: 14),
            if (!finished)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: onHero, foregroundColor: AppColors.plum),
                onPressed: () =>
                    context.push(track.nextIsQuiz ? Routes.quiz(track.nextId) : Routes.lesson(track.nextId)),
                icon: Icon(track.nextIsQuiz ? Icons.quiz_outlined : Icons.play_arrow_rounded),
                label: Text(track.nextIsQuiz ? 'Take the topic quiz' : 'Continue lesson'),
              ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: onHero),
              onPressed: () => context.push(Routes.track(track.slug)),
              child: const Text('See the track'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Streak, job readiness and the next interview, each one tap away from its details.
class _StatChips extends StatelessWidget {
  const _StatChips(this.home);

  final Home home;

  @override
  Widget build(BuildContext context) {
    final interview = home.interview;
    final days = home.streakDays;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ActionChip(
          avatar: const Icon(Icons.local_fire_department_outlined, size: 18),
          label: Text(days == 0 ? 'No streak yet' : '$days-day streak'),
          onPressed: () => _sheet(context, _StreakDetails(home)),
        ),
        ActionChip(
          avatar: const Icon(Icons.track_changes, size: 18),
          label: Text('Job ready ${home.readiness}%'),
          onPressed: () => _sheet(context, _ReadinessDetails(home)),
        ),
        if (interview != null)
          ActionChip(
            avatar: const Icon(Icons.event_outlined, size: 18),
            label: Text(_interviewLabel(interview)),
            onPressed: () => context.push(Routes.interviewPlan(interview['id'] as String)),
          ),
      ],
    );
  }

  static String _interviewLabel(Json plan) {
    final when = DateTime.parse(plan['interviewAt'] as String).toLocal();
    final now = DateTime.now();
    final days = DateTime(when.year, when.month, when.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    return switch (days) {
      < 0 => 'Interview passed',
      0 => 'Interview today',
      1 => 'Interview tomorrow',
      _ => 'Interview in $days days',
    };
  }

  static void _sheet(BuildContext context, Widget child) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: child)),
      );
}

class _UpNextTile extends StatelessWidget {
  const _UpNextTile(this.item);

  final UpNext item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locked = item.kind == 'locked';
    return ListTile(
      enabled: !locked,
      leading: Icon(locked
          ? Icons.lock_outline
          : item.kind == 'quiz'
              ? Icons.quiz_outlined
              : Icons.menu_book_outlined),
      title: Text(item.title),
      // a locked step says what opens it
      subtitle: locked
          ? Text('Opens after you pass the topic quiz', style: TextStyle(color: theme.colorScheme.secondary))
          : Text(item.subtitle),
      trailing: locked ? null : const Icon(Icons.chevron_right),
      onTap: locked
          ? null
          : () => context.push(item.kind == 'quiz' ? Routes.quiz(item.id) : Routes.lesson(item.id)),
    );
  }
}

class _StreakDetails extends StatelessWidget {
  const _StreakDetails(this.home);

  final Home home;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${home.streakDays} day${home.streakDays == 1 ? '' : 's'} in a row', style: theme.textTheme.titleLarge),
        Text('Longest: ${home.longestStreak} · study a little each day to keep it going'),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 7; i++)
              Semantics(
                label: '${days[i]} ${home.weekDone[i] ? 'studied' : 'not studied'}',
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: home.weekDone[i] ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
                  child: Text(
                    days[i],
                    style: TextStyle(color: home.weekDone[i] ? theme.colorScheme.onPrimary : null, fontSize: 13),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ReadinessDetails extends StatelessWidget {
  const _ReadinessDetails(this.home);

  final Home home;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Job ready: ${home.readiness}%', style: Theme.of(context).textTheme.titleLarge),
          const Text('Made of your skills, your CV and your interview practice.'),
          const SizedBox(height: 12),
          _bar('Skills', home.skillsReadiness),
          _bar('CV', home.cvReadiness),
          if (home.interviewReadiness != null) _bar('Interview', home.interviewReadiness!),
        ],
      );

  Widget _bar(String label, int value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(width: 84, child: Text(label)),
            Expanded(child: LinearProgressIndicator(value: value / 100, minHeight: 6, borderRadius: BorderRadius.circular(3))),
            SizedBox(width: 48, child: Text('$value%', textAlign: TextAlign.end)),
          ],
        ),
      );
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
