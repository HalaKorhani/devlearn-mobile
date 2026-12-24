import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/plum.dart';
import '../../learning/domain/models.dart';
import '../data/interview_repository.dart';
import '../domain/voice.dart';

const _outcomes = {'offer': 'Got an offer', 'next_round': 'Next round', 'rejected': 'Not this time', 'waiting': 'Waiting to hear'};

class PlanScreen extends ConsumerWidget {
  const PlanScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(interviewPlanProvider(id));
    void refresh() => ref
      ..invalidate(interviewPlanProvider(id))
      ..invalidate(interviewsProvider)
      ..invalidate(voiceAccessProvider);
    final voice = ref.watch(voiceAccessProvider).valueOrNull ?? const VoiceAccess();

    Future<void> run(Future<void> Function() action) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await action();
      } on ApiException catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    Future<void> remove() async {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete this plan?'),
          content: const Text('Its sessions and your answers are deleted here and on the website. This cannot be undone.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
          ],
        ),
      );
      if (sure != true) return;
      await run(() async {
        await ref.read(interviewRepositoryProvider).delete(id);
        ref.invalidate(interviewsProvider);
        if (context.mounted) context.pop();
      });
    }

    Future<void> open(String route) async {
      await context.push(route);
      refresh();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(plan.valueOrNull?['jobTitle'] as String? ?? 'Interview'),
        actions: [
          if (plan.hasValue)
            PopupMenuButton<String>(
              tooltip: 'Plan actions',
              onSelected: (v) => v == 'edit' ? open(Routes.interviewEdit(id)) : remove(),
              itemBuilder: (_) => [
                if (plan.value!['past'] != true) const PopupMenuItem(value: 'edit', child: Text('Change date or free hours')),
                const PopupMenuItem(value: 'delete', child: Text('Delete plan')),
              ],
            ),
        ],
      ),
      body: AsyncView<Json>(
        value: plan,
        onRetry: () => ref.invalidate(interviewPlanProvider(id)),
        builder: (p) {
          final theme = Theme.of(context);
          final sessions = listOf(p['sessions'], (j) => j);
          final requirements = listOf(p['requirements'], (j) => j);
          final style = p['style'] as Json;
          final past = p['past'] == true;
          return PageList(
            onRefresh: () => ref.refresh(interviewPlanProvider(id).future),
            children: [
              Text([p['company'], p['typesLabel']].nonNulls.join(' · ')),
              Text('${p['when']}'),
              const SizedBox(height: 8),
              Text(countdownText(p['countdown'] as Json), style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (p['readiness'] as int) / 100,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              Text('Readiness ${p['readiness']}%'),
              const SizedBox(height: 12),
              if (past)
                _OutcomeCard(
                  outcome: p['outcome'] as String?,
                  onPick: (outcome) => run(() async {
                    await ref.read(interviewRepositoryProvider).outcome(id, outcome, p['outcomeNote'] as String? ?? '');
                    refresh();
                  }),
                )
              else
                Card(child: ListTile(title: Text('${style['label']}'), subtitle: Text('${style['text']}'))),
              if ((p['topQuestionCount'] as int) > 0) ...[
                SectionTitle('Practise the ${p['topQuestionCount']} most likely questions'),
                if (voice.allowed) ...[
                  _ModeCard(
                    icon: Icons.record_voice_over_outlined,
                    title: 'Voice interview',
                    text: voice.interview ? 'They ask out loud, you answer' : 'Included in the Pro and Ultra plans',
                    highlight: voice.interview,
                    onTap: () => open(Routes.interviewVoice(id)),
                  ),
                  _ModeCard(
                    icon: Icons.mic_none,
                    title: 'Answer out loud',
                    text: 'One at a time, see how you sounded',
                    onTap: () => open(Routes.interviewTop(id, speak: true)),
                  ),
                ],
                _ModeCard(
                  icon: Icons.keyboard_outlined,
                  title: 'Type your answers',
                  text: 'Best for code questions',
                  onTap: () => open(Routes.interviewTop(id)),
                ),
              ],
              const SectionTitle('Your sessions'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final s in sessions) _SessionTile(s, onTap: () => open(Routes.interviewSession(s['id'] as String))),
                  ],
                ),
              ),
              if (requirements.isNotEmpty) ...[
                const SectionTitle('What the interview will test'),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final r in requirements)
                        ListTile(
                          leading: Icon(
                            r['practised'] == true ? Icons.check_circle : Icons.radio_button_unchecked,
                            semanticLabel: r['practised'] == true ? 'Practised' : 'Not practised yet',
                          ),
                          title: Text('${r['name']}${r['mustHave'] == true ? '' : ' (nice to have)'}'),
                          subtitle: (r['summary'] as String? ?? '').isEmpty ? null : Text('${r['summary']}'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// One way to practise.
class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.icon, required this.title, required this.text, required this.onTap, this.highlight = false});

  final IconData icon;
  final String title, text;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final tile = ListTile(
      iconColor: highlight ? Colors.white : null,
      textColor: highlight ? Colors.white : null,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(text, style: highlight ? const TextStyle(color: onPlumSoft) : null),
      trailing: const Icon(Icons.chevron_right),
      onTap: highlight ? null : onTap,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: highlight
          ? PlumCard(onTap: onTap, padding: const EdgeInsets.symmetric(vertical: 6), child: tile)
          : Card(clipBehavior: Clip.antiAlias, child: tile),
    );
  }
}

class _OutcomeCard extends StatelessWidget {
  const _OutcomeCard({required this.outcome, required this.onPick});

  final String? outcome;
  final void Function(String?) onPick;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How did it go?', style: Theme.of(context).textTheme.titleMedium),
              Wrap(
                spacing: 8,
                children: [
                  for (final o in _outcomes.entries)
                    ChoiceChip(
                      label: Text(o.value),
                      selected: outcome == o.key,
                      onSelected: (v) => onPick(v ? o.key : null),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _SessionTile extends StatelessWidget {
  const _SessionTile(this.session, {required this.onTap});

  final Json session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final state = session['state'] as String;
    final (icon, label) = switch (state) {
      'done' => (Icons.check_circle, 'Done'),
      'now' => (Icons.play_circle, 'Now'),
      'today' => (Icons.today, 'Today'),
      'missed' => (Icons.history, 'Missed'),
      _ => (Icons.event_outlined, ''),
    };
    final focus = (session['focusNames'] as List).join(', ');
    return ListTile(
      leading: Icon(icon),
      title: Text('${session['when']} · ${session['minutes']} min'),
      subtitle: Text([session['kindText'], if (focus.isNotEmpty) focus].join(' · ')),
      trailing: label.isEmpty ? const Icon(Icons.chevron_right) : Text(label),
      onTap: onTap,
    );
  }
}
