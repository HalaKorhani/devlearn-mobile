import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../home/presentation/home_screen.dart';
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

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(technologyProvider(widget.slug));
    return Scaffold(
      appBar: AppBar(title: Text(detail.valueOrNull?.technology.name ?? 'Track')),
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
    return [
      if (t.subtitle.isNotEmpty) Text(t.subtitle, style: Theme.of(context).textTheme.titleMedium),
      if (t.description.isNotEmpty) ...[const SizedBox(height: 8), Text(t.description)],
      SectionTitle(d.enrolledLevel == null ? 'Choose your level' : 'Level (your progress is kept if you switch)'),
      for (final level in d.levels) _levelCard(context, d, level),
      const SectionTitle('Topics'),
      if (t.topics.isEmpty) const Text('This track has no published topics yet. Check back soon.'),
      for (final topic in t.topics)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          // a new key after enrolling or finishing, so the right topic opens
          child: _TopicCard(key: ValueKey('${topic.id}-${topic.status}'), topic: topic),
        ),
    ];
  }

  Widget _levelCard(BuildContext context, TechnologyDetail d, LevelInfo info) {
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
                  onPressed: _busyLevel == null ? () => _choose(d, info.level) : null,
                  child: Text(_busyLevel == info.level
                      ? 'Saving…'
                      : d.enrolledLevel == null
                          ? 'Enroll'
                          : 'Switch to this track'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A topic of the outline. Finished and current topics open to show their lessons; later ones stay locked.
class _TopicCard extends StatelessWidget {
  const _TopicCard({super.key, required this.topic});

  final TopicSummary topic;

  @override
  Widget build(BuildContext context) {
    final locked = topic.status == 'locked';
    final icon = switch (topic.status) {
      'done' => Icons.check_circle,
      'locked' => Icons.lock_outline,
      _ => Icons.play_circle_outline,
    };
    final title = Text('${topic.order}. ${topic.name}');
    final subtitle = Text('${topic.lessonsDone} of ${topic.lessonCount} lessons');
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
                onTap: () => quizComingSoon(context),
              ),
          ],
        ),
      );
}
