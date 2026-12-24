import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/plum.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../learning/data/learning_repository.dart';
import '../../learning/domain/models.dart';

const _levels = {
  'student': ('Student', 'Still studying or just starting. I want the fundamentals in order.'),
  'junior': ('Junior', '0–2 years. I can ship features but want to fill the gaps.'),
  'mid': ('Mid-level', '2–5 years. I want depth, patterns and a new stack.'),
  'senior': ('Senior', '5+ years. I am here for interview prep and new technologies.'),
};

const _goals = {
  'first_job': 'Get my first job',
  'switch': 'Switch stack',
  'interview': 'Pass interviews',
  'side_project': 'Build a side project',
  'freelance': 'Freelance',
  'promotion': 'Get promoted',
};

final _catalogProvider =
    FutureProvider.autoDispose<Json>((ref) => ref.watch(learningRepositoryProvider).catalog());

/// The website's two onboarding steps: pick technologies, then level, pace and goals.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> with SubmitState {
  int _step = 1;
  final _picked = <String>{};
  final _chosenGoals = <String>{};
  String? _level;
  int _sessions = 2;
  Future<List<Json>>? _preview;

  void _toStepTwo() => setState(() {
        _step = 2;
        error = null;
        _preview = ref.read(learningRepositoryProvider).trackPreview(_picked.toList());
        _preview!.ignore(); // a failure is shown where the preview goes
      });

  void _finish() => submit(() async {
        await ref.read(learningRepositoryProvider).completeOnboarding(
              level: _level!,
              sessionsPerDay: _sessions,
              goals: _chosenGoals.toList(),
              technologyIds: _picked.toList(),
            );
        final auth = ref.read(authControllerProvider);
        if (auth is AuthSignedIn) {
          ref.read(authControllerProvider.notifier).accountChanged(auth.account.copyWith(onboardingDone: true));
        }
      });

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step = 1);
      },
      child: Scaffold(
        appBar: plumAppBar(
          context,
          title: Text('Step $_step of 2'),
          leading: _step == 2 ? BackButton(onPressed: () => setState(() => _step = 1)) : null,
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () => ref.read(authControllerProvider.notifier).logout(),
              child: const Text('Log out'),
            ),
          ],
        ),
        body: _step == 1 ? _pickStep(context) : _levelStep(context),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: _step == 1
                ? FilledButton(
                    onPressed: _picked.isEmpty ? null : _toStepTwo,
                    child: Text(_picked.isEmpty ? 'Pick a technology' : 'Continue'),
                  )
                : SubmitButton(
                    label: _level == null ? 'Pick your level' : 'Start learning',
                    busy: busy,
                    onPressed: () {
                      if (_level != null) _finish();
                    },
                  ),
          ),
        ),
      ),
    );
  }

  Widget _pickStep(BuildContext context) => AsyncView<Json>(
        value: ref.watch(_catalogProvider),
        onRetry: () => ref.invalidate(_catalogProvider),
        builder: (catalog) {
          final domains = listOf(catalog['domains'], Domain.new);
          final technologies = listOf(catalog['technologies'], Technology.new);
          return PageList(
            header: _header(context, 'What do you want to learn?', 'Pick one or more. You can add others later.'),
            children: [
              for (final d in domains) ...[
                SectionTitle(d.name),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (final t in technologies.where((t) => t.domainId == d.id))
                      CheckboxListTile(
                        title: Text(t.name),
                        subtitle: Text(_size(t.levelLessons)),
                        value: _picked.contains(t.id),
                        // a technology with no lessons yet cannot be picked
                        onChanged: t.levelLessons.isEmpty
                            ? null
                            : (v) => setState(() => v! ? _picked.add(t.id) : _picked.remove(t.id)),
                      ),
                  ]),
                ),
              ],
            ],
          );
        },
      );

  String _size(List<int> lessons) {
    if (lessons.isEmpty) return 'Coming soon';
    final min = lessons.reduce((a, b) => a < b ? a : b);
    final max = lessons.reduce((a, b) => a > b ? a : b);
    if (lessons.length == 1) return '$min lesson${min == 1 ? '' : 's'}';
    return '${lessons.length} levels · ${min == max ? '$min' : '$min–$max'} lessons each';
  }

  Widget _header(BuildContext context, String title, String text) => PlumHeader(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlumProgress(_step / 2),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white)),
            const SizedBox(height: 4),
            Text(text, style: const TextStyle(color: onPlumSoft)),
          ],
        ),
      );

  Widget _levelStep(BuildContext context) => PageList(
        key: const ValueKey('level'), // starts at the top, not where step one was scrolled to
        header: _header(context, 'Where are you starting from?', 'This picks the lessons that fit you.'),
        children: [
          const SectionTitle('Your level'),
          RadioGroup<String>(
            groupValue: _level,
            onChanged: (v) => setState(() => _level = v),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final e in _levels.entries)
                  RadioListTile<String>(value: e.key, title: Text(e.value.$1), subtitle: Text(e.value.$2)),
              ]),
            ),
          ),
          if (_level != null) _previewView(),
          const SectionTitle('Sessions per day'),
          const Text('Each session is about 15 minutes: one lesson or one quiz.'),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [for (var i = 1; i <= 4; i++) ButtonSegment(value: i, label: Text('$i'))],
            selected: {_sessions},
            onSelectionChanged: (s) => setState(() => _sessions = s.first),
          ),
          const SectionTitle('Goals (optional)'),
          Wrap(
            spacing: 8,
            children: [
              for (final g in _goals.entries)
                FilterChip(
                  label: Text(g.value),
                  selected: _chosenGoals.contains(g.key),
                  onSelected: (v) => setState(() => v ? _chosenGoals.add(g.key) : _chosenGoals.remove(g.key)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Messages(error: error),
        ],
      );

  Widget _previewView() {
    // students share the Fresh / Junior track
    final track = _level == 'mid' || _level == 'senior' ? _level! : 'junior';
    return FutureBuilder<List<Json>>(
      future: _preview,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Text(e is ApiException ? e.message : 'Could not load the preview.');
        }
        if (!snapshot.hasData) return const LinearProgressIndicator();
        return Column(
          children: [
            for (final p in snapshot.data!)
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: Text('${p['name']} · ${trackLabels[track]}'),
                subtitle: Text(_trackLine((p['tracks'] as Json)[track] as Json)),
              ),
          ],
        );
      },
    );
  }

  String _trackLine(Json t) {
    final topics = t['publishedTopics'] as int;
    if (topics == 0) return 'This level is coming soon';
    final weeks = t['estimatedWeeks'];
    return '$topics topics${weeks == null ? '' : ' · $weeks weeks'}';
  }
}
