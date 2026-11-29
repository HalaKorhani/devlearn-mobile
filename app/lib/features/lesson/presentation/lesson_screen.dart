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

  Future<void> _complete() async {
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
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lesson = ref.watch(lessonProvider(widget.id));
    return Scaffold(
      appBar: AppBar(title: Text(lesson.valueOrNull?.topicName ?? 'Lesson')),
      body: AsyncView<Lesson>(
        value: lesson,
        onRetry: () => ref.invalidate(lessonProvider(widget.id)),
        builder: (data) => SelectionArea(child: PageList(children: _sections(context, data))),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, Lesson lesson) {
    final theme = Theme.of(context);
    Widget gap(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 16), child: child);

    final completed = lesson.completed || _justCompleted;
    final index = lesson.siblings.indexWhere((l) => l.id == lesson.id);
    final previous = index > 0 ? lesson.siblings[index - 1] : null;
    final next = index >= 0 && index < lesson.siblings.length - 1 ? lesson.siblings[index + 1] : null;
    final quizOpen = lesson.quiz != null &&
        lesson.siblings.isNotEmpty &&
        lesson.siblings.every((l) => l.id == lesson.id ? completed : l.completed);

    return [
      gap(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(lesson.title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text([
            lesson.technologyName,
            '${lesson.readingMin} min read',
            if (lesson.exerciseMin > 0) '${lesson.exerciseMin} min exercise',
          ].join(' · ')),
        ],
      )),
      for (final block in lesson.blocks) gap(BlockView(block)),
      if (lesson.tutorEnabled)
        gap(OutlinedButton.icon(
          onPressed: () => context.push(Routes.tutor(lesson.id)),
          icon: const Icon(Icons.forum_outlined),
          label: const Text('Ask the AI tutor'),
        )),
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
      const Divider(),
      const SizedBox(height: 8),
      Messages(error: _error),
      FilledButton.icon(
        onPressed: completed || _saving ? null : _complete,
        icon: const Icon(Icons.check),
        label: Text(completed ? 'Completed' : (_saving ? 'Saving…' : 'Mark lesson complete')),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          if (previous != null)
            Expanded(
              child: OutlinedButton(
                onPressed: () => context.pushReplacement(Routes.lesson(previous.id)),
                child: const Text('Previous'),
              ),
            ),
          if (previous != null && (next != null || lesson.quiz != null)) const SizedBox(width: 12),
          if (next != null)
            Expanded(
              child: OutlinedButton(
                onPressed: () => context.pushReplacement(Routes.lesson(next.id)),
                child: const Text('Next lesson'),
              ),
            )
          else if (lesson.quiz != null)
            Expanded(
              child: OutlinedButton.icon(
                onPressed: quizOpen ? () => context.push(Routes.quiz(lesson.quiz!.id)) : null,
                icon: Icon(quizOpen ? Icons.quiz_outlined : Icons.lock_outline),
                label: const Text('Topic quiz'),
              ),
            ),
        ],
      ),
      const SizedBox(height: 24),
    ];
  }
}
