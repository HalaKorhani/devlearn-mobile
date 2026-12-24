import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/domain/models.dart';
import '../data/interview_repository.dart';
import '../data/voice_devices.dart';
import '../domain/voice.dart';
import 'answer_recorder.dart';

const microphoneBlocked = "DevLearn may not use the microphone. Allow it in your phone's settings, under Apps > DevLearn > Permissions.";

/// "Listening", the time against the expected length, and the live level.
class RecordingMeter extends StatelessWidget {
  const RecordingMeter(this.recorder, {super.key, required this.targetSec, this.label = 'Listening'});

  final AnswerRecorder recorder;
  final int targetSec;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: recorder,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(label, style: theme.textTheme.titleMedium?.copyWith(color: scheme.primary)),
              Text('${clock(recorder.seconds)}, aim for ${clock(targetSec)}'),
            ],
          ),
          const SizedBox(height: 8),
          ExcludeSemantics(
            child: SizedBox(
              height: 48,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final level in recorder.wave)
                    Container(
                      width: 5,
                      height: 5 + 43 * level,
                      decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(3)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pace, filler words, hedging and long pauses, measured from the recording. [delivery] is what the server returned.
class DeliveryStats extends StatelessWidget {
  const DeliveryStats(this.delivery, {super.key});

  final Json delivery;

  @override
  Widget build(BuildContext context) {
    final pace = (delivery['pace_wpm'] as num?)?.toInt();
    final paceHint = switch (pace) { null => 'Too short to say', > 170 => 'Fast, slow down a little', < 110 => 'Slow', _ => 'Easy to follow' };
    final items = [
      (pace == null ? '–' : '$pace', 'words a minute', paceHint),
      ('${delivery['filler_words'] ?? 0}', 'filler words', 'um, like, you know'),
      ('${delivery['hedges'] ?? 0}', 'times unsure', '"I think", "maybe"'),
      ('${delivery['long_pauses'] ?? 0}', 'long pauses', 'over 3 seconds'),
    ];
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, box) {
            // one under the other when the learner uses large text
            final columns = box.maxWidth / 2 < MediaQuery.textScalerOf(context).scale(130) ? 1 : 2;
            return Wrap(
              runSpacing: 14,
              children: [
                for (final (value, what, hint) in items)
                  SizedBox(
                    width: box.maxWidth / columns,
                    child: MergeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(value, style: theme.textTheme.titleLarge),
                          Text(what),
                          Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Answer one question out loud: record, listen back, submit. [onAnswer] saves the text.
class SpeakPanel extends ConsumerStatefulWidget {
  const SpeakPanel({super.key, required this.question, required this.leftSec, required this.saving, required this.onAnswer});

  final Json question;
  final int leftSec;
  final bool saving;
  final void Function(String text, int durationSec, Json delivery, int leftSec) onAnswer;

  @override
  ConsumerState<SpeakPanel> createState() => _SpeakPanelState();
}

class _SpeakPanelState extends ConsumerState<SpeakPanel> with SubmitState {
  late final Microphone _mic = ref.read(microphoneProvider);
  late final Speaker _speaker = ref.read(speakerProvider);
  late final _recorder = AnswerRecorder(_mic);
  late final AppLifecycleListener _life = AppLifecycleListener(onHide: () {
    if (_recorder.recording) _stop();
  });
  Recording? _recording;

  /// The recording as text, kept so that a failed save does not pay for reading it twice.
  Json? _heard;
  bool _playing = false;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _life; // starts listening
  }

  @override
  void dispose() {
    _life.dispose();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    setState(() => error = null);
    try {
      if (!await _mic.allowed()) {
        if (mounted) setState(() => error = microphoneBlocked);
        return;
      }
      if (!mounted) return;
      await _recorder.start(maxSec: widget.leftSec.clamp(5, maxAnswerSec), onEnd: (_) => _stop());
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => error = 'The microphone could not be used. Close other apps that record, then try again.');
    } finally {
      _starting = false;
    }
  }

  Future<void> _stop() async {
    try {
      final recording = await _recorder.stop();
      if (mounted) setState(() => _recording = recording);
    } catch (_) {
      if (mounted) setState(() => error = 'The recording could not be saved. Please record it again.');
    }
  }

  Future<void> _listen() async {
    if (_playing) return _speaker.stop();
    setState(() => _playing = true);
    final played = await _speaker.playFile(_recording!.path);
    if (!mounted) return;
    setState(() {
      _playing = false;
      if (!played) error = 'The recording could not be played. You can still submit it.';
    });
  }

  Future<void> _again() async {
    await _speaker.stop();
    await _recorder.discard();
    if (mounted) {
      setState(() {
        _recording = null;
        _heard = null;
        error = null;
      });
    }
  }

  void _submit() => submit(() async {
        final recording = _recording!;
        await _speaker.stop();
        final heard = _heard ?? await ref
            .read(interviewRepositoryProvider)
            .transcribe(recording.bytes, recording.durationSec, '${widget.question['prompt']}', recording.speech);
        if (heard['kind'] == 'nothing') throw const ApiException('We could not hear an answer. Please record it again.');
        if (!mounted) return;
        _heard = heard;
        widget.onAnswer(heard['text'] as String, recording.durationSec, heard['delivery'] as Json, heard['leftSec'] as int);
      });

  @override
  Widget build(BuildContext context) {
    // keeps both open while this panel is on screen
    ref
      ..watch(microphoneProvider)
      ..watch(speakerProvider);
    final target = answerSec(widget.question);
    final recording = _recording;
    if (widget.leftSec < 5 && recording == null) {
      return const Text("You have used today's voice minutes. They come back tomorrow. You can type this answer.");
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_recorder.recording) ...[
          RecordingMeter(_recorder, targetSec: target, label: 'Recording'),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _stop, icon: const Icon(Icons.stop), label: const Text('Stop')),
        ] else if (recording != null) ...[
          Text('Your answer is ${clock(recording.durationSec)} long. It becomes text and the recording is not kept.'),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: busy ? null : _listen,
            icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
            label: Text(_playing ? 'Stop listening' : 'Listen back'),
          ),
          Messages(error: error),
          SubmitButton(label: 'Get my score', busy: busy || widget.saving, onPressed: _submit),
          TextButton(onPressed: busy || widget.saving ? null : _again, child: const Text('Record again')),
        ] else ...[
          Text('Aim for about ${clock(target)}. You have ${clock(widget.leftSec)} of voice left today.'),
          Messages(error: error),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _start, icon: const Icon(Icons.mic), label: const Text('Start recording')),
        ],
      ],
    );
  }
}
