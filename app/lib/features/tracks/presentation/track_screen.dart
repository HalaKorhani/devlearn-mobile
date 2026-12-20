import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../learning/data/learning_repository.dart';
import '../../learning/domain/models.dart';

/// One technology: its level tracks and the topic outline of the learner's level.
class TrackScreen extends ConsumerStatefulWidget {
  const TrackScreen({super.key, required this.slug});

  final String slug;

  @override
  ConsumerState<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends ConsumerState<TrackScreen> {
  String? _busyLevel;

  Future<void> _choose(TechnologyDetail detail, String level) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyLevel = level);
    try {
      await ref.read(learningRepositoryProvider).enroll(detail.technology.id, level);
      ref
        ..invalidate(technologyProvider(widget.slug))
        ..invalidate(topicProvider)
        ..invalidate(homeProvider);
      messenger.showSnackBar(const SnackBar(content: Text('Your track is set.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busyLevel = null);
    }
  }

  /// The level list, in a sheet: switching keeps the learner's progress.
  Future<void> _levels(TechnologyDetail d) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('Level', style: Theme.of(sheet).textTheme.titleLarge),
              const Padding(
                padding: EdgeInsets.only(top: 4, bottom: 12),
                child: Text('Your progress is kept if you switch.'),
              ),
              for (final level in d.levels)
                _levelCard(sheet, d, level, onChosen: () => Navigator.of(sheet).pop()),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(technologyProvider(widget.slug));
    final d = detail.valueOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(d?.technology.name ?? 'Track'),
        actions: [
          if (d?.enrolledLevel != null)
            TextButton.icon(
              onPressed: () => _levels(d!),
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Level'),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: AsyncView<TechnologyDetail>(
        value: detail,
        onRetry: () => ref.invalidate(technologyProvider(widget.slug)),
        builder: (d) => PageList(
          onRefresh: () {
            ref.invalidate(topicProvider);
            return ref.refresh(technologyProvider(widget.slug).future);
          },
          children: _sections(context, d),
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, TechnologyDetail d) {
    final t = d.technology;
    final enrolled = d.enrolledLevel != null;
    final topics = [
      if (t.topics.isEmpty) const Text('This track has no published topics yet. Check back soon.'),
      for (final (i, topic) in t.topics.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          // a new key after enrolling or finishing, so the right topic opens
          child: _TopicCard(
            key: ValueKey('${topic.id}-${topic.status}'),
            topic: topic,
            // the first locked topic says what opens it
            lockedBy: topic.status == 'locked' && i > 0 && t.topics[i - 1].status != 'locked' ? t.topics[i - 1].name : null,
          ),
        ),
    ];
    if (enrolled) {
      // learners who already picked a level see their progress and path first
      return [
        _ProgressCard(detail: d),
        const SectionTitle('Your path'),
        ...topics,
      ];
    }
    return [
      if (t.subtitle.isNotEmpty) Text(t.subtitle, style: Theme.of(context).textTheme.titleMedium),
      if (t.description.isNotEmpty) ...[const SizedBox(height: 8), Text(t.description)],
      const SectionTitle('Choose your level'),
      for (final level in d.levels) _levelCard(context, d, level),
      const SectionTitle('Topics'),
      ...topics,
    ];
  }

  Widget _levelCard(BuildContext context, TechnologyDetail d, LevelInfo info, {VoidCallback? onChosen}) {
    final mine = d.enrolledLevel == info.level;
    final ready = info.topics > 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(trackLabels[info.level] ?? info.level, style: Theme.of(context).textTheme.titleMedium),
                  if (mine) const Chip(label: Text('Your track')),
                  if (!ready && !mine) const Chip(label: Text('Coming soon')),
                ],
              ),
              Text(info.description ?? trackBlurbs[info.level] ?? ''),
              const SizedBox(height: 4),
              Text([
                if (info.weeks != null) '${info.weeks} weeks',
                '${info.topics} topic${info.topics == 1 ? '' : 's'}',
              ].join(' · ')),
              if (!mine && ready) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _busyLevel == null
                      ? () {
                          onChosen?.call();
                          _choose(d, info.level);
                        }
                      : null,
                  child: Text(_busyLevel == info.level
                      ? 'Saving…'
                      : d.enrolledLevel == null
                          ? 'Enroll'
                          : 'Switch to this level'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// How far the learner is in this track, from the topic outline.
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.detail});

  final TechnologyDetail detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final topics = detail.technology.topics;
    final total = topics.fold(0, (n, t) => n + t.lessonCount);
    final done = topics.fold(0, (n, t) => n + t.lessonsDone);
    final pct = total == 0 ? 0 : (done * 100 / total).round();
    final level = trackLabels[detail.enrolledLevel] ?? detail.enrolledLevel ?? '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            SizedBox(
              width: 60,
              height: 60,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: pct / 100,
                    strokeWidth: 6,
                    backgroundColor: theme.colorScheme.outlineVariant,
                    strokeCap: StrokeCap.round,
                  ),
                  Center(child: Text('$pct%', style: theme.textTheme.labelLarge)),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$level track', style: theme.textTheme.titleMedium),
                  Text('$done of $total lessons done'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A topic of the outline. Finished and current topics open to show their lessons; later ones stay locked.
class _TopicCard extends StatelessWidget {
  const _TopicCard({super.key, required this.topic, this.lockedBy});

  final TopicSummary topic;

  /// The topic before this one, when its quiz is what opens this one.
  final String? lockedBy;

  @override
  Widget build(BuildContext context) {
    final locked = topic.status == 'locked';
    final icon = switch (topic.status) {
      'done' => Icons.check_circle,
      'locked' => Icons.lock_outline,
      _ => Icons.play_circle_outline,
    };
    final title = Text('${topic.order}. ${topic.name}');
    final subtitle = locked && lockedBy != null
        ? Text('Pass the $lockedBy quiz to open', style: TextStyle(color: Theme.of(context).colorScheme.secondary))
        : Text('${topic.lessonsDone} of ${topic.lessonCount} lessons');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: locked
          ? ListTile(enabled: false, leading: Icon(icon), title: title, subtitle: subtitle)
          : ExpansionTile(
              leading: Icon(icon),
              title: title,
              subtitle: subtitle,
              shape: const Border(),
              initiallyExpanded: topic.status == 'current',
              children: [_TopicLessons(topic.id)],
            ),
    );
  }
}

class _TopicLessons extends ConsumerWidget {
  const _TopicLessons(this.topicId);

  final String topicId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(topicProvider(topicId)).when(
        loading: () => const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
        error: (e, _) => ListTile(
          title: Text(e is ApiException ? e.message : 'Could not load the lessons.'),
          trailing: const Icon(Icons.refresh),
          onTap: () => ref.invalidate(topicProvider(topicId)),
        ),
        data: (topic) => Column(
          children: [
            for (final l in topic.lessons)
              ListTile(
                leading: Icon(l.completed ? Icons.check : Icons.menu_book_outlined),
                title: Text(l.title),
                subtitle: Text('${l.durationMin} min'),
                onTap: () => context.push(Routes.lesson(l.id)),
              ),
            if (topic.quiz != null)
              ListTile(
                enabled: topic.quiz!.unlocked || topic.quizPassed,
                leading: Icon(topic.quizPassed
                    ? Icons.verified
                    : topic.quiz!.unlocked
                        ? Icons.quiz_outlined
                        : Icons.lock_outline),
                title: const Text('Topic quiz'),
                subtitle: Text(topic.quizPassed
                    ? 'Passed'
                    : '${topic.quiz!.questions} questions · pass ${topic.quiz!.passMark}%'),
                onTap: () => context.push(Routes.quiz(topic.quiz!.id)),
              ),
          ],
        ),
      );
}
