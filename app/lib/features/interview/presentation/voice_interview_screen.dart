import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/plum.dart';
import '../../learning/domain/models.dart';
import '../../lesson/presentation/block_view.dart';
import '../data/interview_repository.dart';
import '../data/voice_devices.dart';
import '../domain/voice.dart';
import 'voice_controller.dart';
import 'voice_widgets.dart';

/// The hands-free voice interview over a plan's most likely questions, or one session's questions: how it works, the
/// interview, then the report.
class VoiceInterviewScreen extends ConsumerStatefulWidget {
  const VoiceInterviewScreen({super.key, required this.planId, this.sessionId});

  final String planId;
  final String? sessionId;

  @override
  ConsumerState<VoiceInterviewScreen> createState() => _VoiceInterviewScreenState();
}

class _VoiceInterviewScreenState extends ConsumerState<VoiceInterviewScreen> {
  late Future<(VoiceAccess, List<Json>)> _loading = _load();
  VoiceController? _voice;
  AppLifecycleListener? _life;
  late final _keepAwake = ref.read(keepAwakeProvider);
  String? _error;
  bool _starting = false;

  Future<(VoiceAccess, List<Json>)> _load() async {
    final repo = ref.read(interviewRepositoryProvider);
    final (access, view) = await (
      repo.voice(),
      widget.sessionId == null ? repo.top(widget.planId) : repo.session(widget.sessionId!),
    ).wait;
    return (access, listOf(view['questions'], (j) => j));
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  void _close() {
    _life?.dispose();
    _life = null;
    if (_voice != null) unawaited(_keepAwake(false));
    _voice?.dispose();
    _voice = null;
  }

  Future<void> _start(VoiceAccess access, List<Json> questions) async {
    if (_starting) return;
    _starting = true;
    setState(() => _error = null);
    final mic = ref.read(microphoneProvider);
    try {
      final allowed = await mic.allowed();
      if (!mounted) return;
      if (!allowed) return setState(() => _error = microphoneBlocked);
      final voice = VoiceController(
        repo: ref.read(interviewRepositoryProvider),
        mic: mic,
        speaker: ref.read(speakerProvider),
        questions: questions,
        leftSec: access.leftSec,
      );
      _life = AppLifecycleListener(onHide: () => voice.away = true, onShow: () => voice.away = false);
      unawaited(_keepAwake(true));
      setState(() => _voice = voice);
      voice.start();
    } catch (_) {
      if (mounted) setState(() => _error = 'The microphone could not be used. Close other apps that record, then try again.');
    } finally {
      _starting = false;
    }
  }

  void _again() => setState(() {
        _close();
        _loading = _load(); // the voice minutes left have changed
      });

  void _back() => context.canPop() ? context.pop() : context.go(Routes.interviewPlan(widget.planId));

  Future<void> _confirmEnd() async {
    final voice = _voice!;
    final end = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End the interview?'),
        content: const Text('You will see the report for the questions you answered.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep going')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('End')),
        ],
      ),
    );
    if (end == true && mounted && voice.phase != VoicePhase.report) voice.end();
  }

  @override
  Widget build(BuildContext context) {
    // keeps both open while this screen is
    ref
      ..watch(microphoneProvider)
      ..watch(speakerProvider);
    final voice = _voice;
    if (voice == null) {
      return FutureBuilder(
        future: _loading,
        builder: (context, load) {
          final data = load.connectionState == ConnectionState.done ? load.data : null;
          return Scaffold(
            appBar: plumAppBar(context, title: const Text('Voice interview')),
            body: load.hasError && load.connectionState == ConnectionState.done
                ? ErrorView(message: _message(load.error!), onRetry: () => setState(() => _loading = _load()))
                : data == null
                    ? const Center(child: CircularProgressIndicator())
                    : _intro(data.$1, data.$2),
            bottomNavigationBar: data == null ? null : _startBar(data.$1, data.$2),
          );
        },
      );
    }
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) => voice.phase == VoicePhase.report
          ? _Report(voice: voice, onAgain: _again, onBack: _back)
          : PopScope(
              canPop: false,
              onPopInvokedWithResult: (popped, _) {
                if (!popped) _confirmEnd();
              },
              child: _Live(voice: voice, onEnd: _confirmEnd),
            ),
    );
  }

  static String _message(Object error) {
    final cause = error is ParallelWaitError ? (error.errors as (AsyncError?, AsyncError?)) : null;
    final first = cause == null ? error : (cause.$1 ?? cause.$2)!.error;
    return first is ApiException ? first.message : 'Something went wrong. Please try again.';
  }

  Widget _intro(VoiceAccess access, List<Json> questions) {
    final minutes = (questions.fold(0, (sum, q) => sum + answerSec(q)) / 60).round();
    return PageList(
      header: PlumHeader(
        child: Text(
          '${questions.length} questions, about ${minutes < 1 ? 1 : minutes} min of answers',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white),
        ),
      ),
      children: [
        for (final (title, text) in const [
          ('They ask, you answer out loud', 'Recording starts by itself and stops after a few seconds of silence.'),
          ('Need it again?', 'Say "can you repeat the question?" or tap Repeat.'),
          ('Then your report', 'Your score, how you sounded and what to work on.'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(child: ListTile(title: Text(title), subtitle: Text(text))),
          ),
        const Text('Headphones help. Your recordings become text and are not kept.'),
      ],
    );
  }

  Widget _startBar(VoiceAccess access, List<Json> questions) {
    final enough = access.leftSec >= 60;
    return BottomActions(children: [
      Text(
        !access.interview
            ? 'The voice interview is part of the Pro and Ultra plans.'
            : enough
                ? '${access.leftSec ~/ 60} min of voice left today'
                : 'You have less than a minute of voice left today. Come back tomorrow, or practise by typing.',
        textAlign: TextAlign.center,
      ),
      Messages(error: _error),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: access.interview && enough && questions.isNotEmpty ? () => _start(access, questions) : null,
        child: const Text('Start the interview'),
      ),
    ]);
  }
}

/// The question on top the whole time, the code under it, and the recording controls in reach.
class _Live extends StatelessWidget {
  const _Live({required this.voice, required this.onEnd});

  final VoiceController voice;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = voice.question;
    final index = voice.index;
    final total = voice.questions.length;
    final code = q['codeSnippet'] as String?;
    final phase = voice.phase;
    final (title, text) = switch (phase) {
      VoicePhase.speaking => ('The interviewer is speaking', 'Your microphone turns on when they finish.'),
      VoicePhase.listening => ('Your turn', 'It moves on after ${silenceStop.inSeconds} seconds of silence.'),
      VoicePhase.thinking => ('Got it, one moment', ''),
      _ => ("Let's try that again", voice.notice ?? ''),
    };
    return Scaffold(
      appBar: plumAppBar(
        context,
        title: Text('Question ${voice.index + 1} of $total'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: onEnd,
            child: const Text('End'),
          ),
        ],
      ),
      body: PageList(
        key: ValueKey(voice.index),
        header: PlumHeader(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PlumProgress((voice.index + 1) / total),
              const SizedBox(height: 12),
              Text('${q['prompt']}', style: theme.textTheme.titleLarge?.copyWith(color: Colors.white)),
            ],
          ),
        ),
        children: [
          if (code != null) ...[CodeView(code), const SizedBox(height: 16)],
          SizedBox(height: code == null ? 48 : 0),
          Center(child: _Face(phase)),
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Column(
              children: [
                Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                if (text.isNotEmpty) Text(text, textAlign: TextAlign.center),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomActions(children: [
        if (phase == VoicePhase.listening) ...[
          RecordingMeter(voice.recorder, targetSec: answerSec(q)),
          const SizedBox(height: 12),
          FilledButton(onPressed: voice.done, child: const Text("I'm done")),
          const SizedBox(height: 8),
        ],
        if (phase == VoicePhase.retry) ...[
          FilledButton(onPressed: voice.answerAgain, child: const Text('Answer again')),
          const SizedBox(height: 8),
        ],
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: phase == VoicePhase.thinking ? null : voice.repeat,
              child: const Text('Repeat'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton(
              onPressed: phase == VoicePhase.thinking ? null : () => voice.skip(index),
              child: const Text('Skip'),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face(this.phase);

  final VoicePhase phase;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (phase == VoicePhase.thinking) return const SizedBox.square(dimension: 72, child: CircularProgressIndicator());
    final icon = switch (phase) {
      VoicePhase.speaking => Icons.record_voice_over,
      VoicePhase.listening => Icons.mic,
      _ => Icons.mic_off_outlined,
    };
    return CircleAvatar(
      radius: 36,
      backgroundColor: scheme.secondaryContainer,
      foregroundColor: scheme.onSecondaryContainer,
      child: Icon(icon, size: 34),
    );
  }
}

class _Report extends StatelessWidget {
  const _Report({required this.voice, required this.onAgain, required this.onBack});

  final VoiceController voice;
  final VoidCallback onAgain, onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = VoiceReport(voice.turns);
    final total = voice.questions.length;
    final overall = report.overall;
    Widget list(List<String> items) => Card(
          child: Column(children: [for (final i in items) ListTile(title: Text(i))]),
        );
    return Scaffold(
      appBar: plumAppBar(context, title: const Text('Your report')),
      body: PageList(
        header: PlumHeader(
          child: Column(children: [
            if (overall != null) ...[
              Text(
                '$overall',
                semanticsLabel: '$overall out of 100',
                style: theme.textTheme.displayLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
              ),
              Text(report.band, style: theme.textTheme.titleLarge?.copyWith(color: Colors.white)),
            ] else
              Text(
                report.scoring > 0
                    ? 'Scoring your answers'
                    : report.answered.isEmpty
                        ? 'No answers this time'
                        : 'Your answers are not scored yet',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(color: Colors.white),
              ),
            const SizedBox(height: 4),
            Text(
              '${report.answered.length} of $total answered, ${clock(report.totalSec)} speaking',
              textAlign: TextAlign.center,
              style: const TextStyle(color: onPlumSoft),
            ),
            if (report.scoring > 0) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(color: Colors.white, backgroundColor: Colors.white24),
            ],
          ]),
        ),
        children: [
          Messages(error: voice.notice),
          if (report.improvements.isNotEmpty) ...[const SectionTitle('Work on'), list(report.improvements)],
          if (report.strengths.isNotEmpty) ...[const SectionTitle('What went well'), list(report.strengths)],
          if (report.answered.isNotEmpty) ...[const SectionTitle('How you sounded'), DeliveryStats(report.delivery)],
          if (voice.turns.isNotEmpty) const SectionTitle('Your answers'),
          for (final turn in voice.turns)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _TurnCard(turn, onRetry: () => voice.score(turn)),
            ),
        ],
      ),
      bottomNavigationBar: BottomActions(children: [
        FilledButton(onPressed: onBack, child: const Text('Back to your plan')),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: onAgain, child: const Text('Practise again')),
      ]),
    );
  }
}

class _TurnCard extends StatelessWidget {
  const _TurnCard(this.turn, {required this.onRetry});

  final Turn turn;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final points = turn.points;
    final feedback = turn.score?['feedback'] as Json?;
    final tip = feedback?['tip'] as String? ?? '';
    Widget part(String title, List<String> items, [Color? color]) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall?.copyWith(color: color)),
              for (final i in items) Text(i),
            ],
          ),
        );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        title: Text('${turn.question['prompt']}'),
        subtitle: Text(
          turn.skipped
              ? 'Skipped'
              : points != null
                  ? '$points/100 · ${turn.score!['band']}'
                  : turn.scoring
                      ? 'Scoring…'
                      : 'Not scored',
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          if (turn.scoreError != null) ...[
            Messages(error: turn.scoreError),
            TextButton(onPressed: onRetry, child: const Text('Try scoring again')),
          ],
          if (feedback != null) ...[
            Text('${feedback['verdict']}'),
            if (strings(feedback['strengths']) case final s when s.isNotEmpty) part('Right', s, scheme.success),
            if (strings(feedback['missing']) case final s when s.isNotEmpty) part('Missing', s, scheme.error),
            if (tip.isNotEmpty) part('Next time', [tip]),
          ],
          if (!turn.skipped)
            part('What you said (${clock(turn.durationSec)}, aim for ${clock(answerSec(turn.question))})', [turn.text]),
          if (strings(turn.question['outline']) case final s when s.isNotEmpty) part('A strong answer covers', s),
        ],
      ),
    );
  }
}
