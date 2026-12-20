import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/data/learning_repository.dart';
import '../../learning/domain/models.dart';
import 'block_view.dart';

class LessonScreen extends ConsumerStatefulWidget {
  const LessonScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends ConsumerState<LessonScreen> {
  final _opened = DateTime.now();
  bool _saving = false;
  bool _justCompleted = false;
  String? _error;

  /// Marks the lesson done; with [then], opens that lesson in its place once it is saved.
  Future<void> _complete({String? then}) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // at most two hours, so a phone left open overnight does not count as study time
      final spent = DateTime.now().difference(_opened).inSeconds.clamp(0, 7200);
      await ref.read(learningRepositoryProvider).completeLesson(widget.id, spent);
      if (!mounted) return;
      setState(() => _justCompleted = true);
      ref
        ..invalidate(lessonProvider(widget.id))
        ..invalidate(topicProvider)
        ..invalidate(technologyProvider)
        ..invalidate(homeProvider);
      if (then != null) context.pushReplacement(Routes.lesson(then));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lesson = ref.watch(lessonProvider(widget.id));
    final data = lesson.valueOrNull;
    final index = data == null ? -1 : data.siblings.indexWhere((l) => l.id == data.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(index >= 0 ? 'Lesson ${index + 1} of ${data!.siblings.length}' : (data?.topicName ?? 'Lesson')),
        actions: [
          if (data != null && data.tutorEnabled)
            TextButton.icon(
              onPressed: () => context.push(Routes.tutor(data.id)),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Tutor'),
            ),
          const SizedBox(width: 4),
        ],
        bottom: index >= 0 ? _StepBar(data!, completed: data.completed || _justCompleted) : null,
      ),
      body: AsyncView<Lesson>(
        value: lesson,
        onRetry: () => ref.invalidate(lessonProvider(widget.id)),
        builder: (data) => SelectionArea(child: PageList(children: _sections(context, data))),
      ),
      bottomNavigationBar: data == null ? null : _actionBar(context, data),
    );
  }

  List<Widget> _sections(BuildContext context, Lesson lesson) {
    final theme = Theme.of(context);
    Widget gap(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 16), child: child);
    final index = lesson.siblings.indexWhere((l) => l.id == lesson.id);
    final previous = index > 0 ? lesson.siblings[index - 1] : null;

    return [
      gap(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(lesson.title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            [
              if (lesson.topicName.isNotEmpty) lesson.topicName else lesson.technologyName,
              '${lesson.readingMin} min read',
              if (lesson.exerciseMin > 0) '${lesson.exerciseMin} min exercise',
            ].join(' · '),
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      )),
      for (final block in lesson.blocks) gap(BlockView(block)),
      if (lesson.faqs.isNotEmpty) ...[
        const SectionTitle('Common questions'),
        gap(Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final f in lesson.faqs)
              ExpansionTile(
                shape: const Border(),
                title: Text(f['question'] as String),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [Text(f['answer'] as String)],
              ),
          ]),
        )),
      ],
      if (previous != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => context.pushReplacement(Routes.lesson(previous.id)),
            icon: const Icon(Icons.chevron_left),
            label: Text('Previous: ${previous.title}'),
          ),
        ),
    ];
  }

  /// The one button that moves the learner on, always in reach at the bottom.
  Widget _actionBar(BuildContext context, Lesson lesson) {
    final theme = Theme.of(context);
    final completed = lesson.completed || _justCompleted;
    final index = lesson.siblings.indexWhere((l) => l.id == lesson.id);
    final next = index >= 0 && index < lesson.siblings.length - 1 ? lesson.siblings[index + 1] : null;
    final quiz = lesson.quiz;
    final quizOpen = quiz != null &&
        lesson.siblings.isNotEmpty &&
        lesson.siblings.every((l) => l.id == lesson.id ? completed : l.completed);
    final left = lesson.siblings.where((l) => l.id != lesson.id && !l.completed).length;

    final String label;
    final VoidCallback? action;
    String? hint;
    if (_saving) {
      label = 'Saving…';
      action = null;
    } else if (!completed) {
      label = next != null ? 'Complete and continue' : 'Complete lesson';
      action = () => _complete(then: next?.id);
      if (next != null) hint = 'Next: ${next.title} · ${next.durationMin} min';
    } else if (next != null) {
      label = 'Next lesson';
      action = () => context.pushReplacement(Routes.lesson(next.id));
      hint = '${next.title} · ${next.durationMin} min';
    } else if (quizOpen) {
      label = 'Take the topic quiz';
      action = () => context.push(Routes.quiz(quiz.id));
      hint = '${quiz.questions} questions · pass ${quiz.passMark}%';
    } else {
      label = 'Done';
      action = () => context.canPop() ? context.pop() : context.go(Routes.home);
      if (quiz != null && left > 0) {
        hint = 'Finish $left more lesson${left == 1 ? '' : 's'} in this topic to open the quiz';
      }
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Messages(error: _error),
              FilledButton.icon(
                onPressed: action,
                icon: Icon(completed ? Icons.arrow_forward : Icons.check),
                label: Text(label),
              ),
              if (hint != null) ...[
                const SizedBox(height: 6),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Where this lesson sits in its topic: one segment per lesson, filled when done.
class _StepBar extends StatelessWidget implements PreferredSizeWidget {
  const _StepBar(this.lesson, {required this.completed});

  final Lesson lesson;
  final bool completed;

  @override
  Size get preferredSize => const Size.fromHeight(12);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = lesson.siblings.where((l) => l.id == lesson.id ? completed : l.completed).length;
    return Semantics(
      label: '$done of ${lesson.siblings.length} lessons done in this topic',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Row(
          children: [
            for (final (i, l) in lesson.siblings.indexed) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: (l.id == lesson.id ? completed : l.completed)
                        ? scheme.primary
                        : l.id == lesson.id
                            ? scheme.primary.withValues(alpha: 0.4)
                            : scheme.outlineVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
