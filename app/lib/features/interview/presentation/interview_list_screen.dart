import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/plum.dart';
import '../../home/presentation/career_switcher.dart';
import '../../learning/domain/models.dart';
import '../data/interview_repository.dart';

class InterviewListScreen extends ConsumerWidget {
  const InterviewListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(interviewsProvider);
    final canCreate = data.valueOrNull?['canCreate'] != false;

    Future<void> open(String route) async {
      await context.push(route);
      ref.invalidate(interviewsProvider);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Career'), bottom: const CareerSwitcher(Routes.interview)),
      floatingActionButton: canCreate && listOf(data.valueOrNull?['plans'], (j) => j).isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => open(Routes.interviewNew),
              icon: const Icon(Icons.add),
              label: const Text('New interview'),
            )
          : null,
      body: AsyncView<Json>(
        value: data,
        onRetry: () => ref.invalidate(interviewsProvider),
        builder: (d) {
          final plans = listOf(d['plans'], (j) => j);
          final upcoming = plans.where((p) => p['past'] != true).firstOrNull;
          return PageList(
            onRefresh: () => ref.refresh(interviewsProvider.future),
            children: [
              if (plans.isEmpty)
                EmptyState(
                  icon: Icons.event_outlined,
                  text: 'Have an interview coming? Paste the job post and get a practice plan that fits your free hours.',
                  actions: [
                    if (canCreate)
                      FilledButton(onPressed: () => open(Routes.interviewNew), child: const Text('New interview')),
                  ],
                ),
              if (!canCreate)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('The free plan includes 1 upcoming interview at a time.'),
                ),
              for (final p in plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _PlanCard(p, highlight: identical(p, upcoming), onTap: () => open(Routes.interviewPlan(p['id'] as String))),
                ),
              const SizedBox(height: 72),
            ],
          );
        },
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard(this.plan, {required this.onTap, this.highlight = false});

  final Json plan;
  final VoidCallback onTap;

  /// The next interview, shown on plum.
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final company = plan['company'] as String?;
    final next = plan['nextSession'] as Json?;
    final readiness = plan['readiness'] as int;
    final onPlum = highlight ? Colors.white : null;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [plan['jobTitle'], company].nonNulls.join(' · '),
          style: theme.textTheme.titleMedium?.copyWith(color: onPlum),
        ),
        Text('${plan['when']} · ${plan['typesLabel']}'),
        const SizedBox(height: 4),
        Text(
          plan['past'] == true
              ? (plan['outcomeText'] as String? ?? 'How did it go?')
              : countdownText(plan['countdown'] as Json),
          style: theme.textTheme.labelLarge?.copyWith(color: onPlum ?? theme.colorScheme.primary),
        ),
        const SizedBox(height: 8),
        if (highlight)
          PlumProgress(readiness / 100)
        else
          LinearProgressIndicator(value: readiness / 100, minHeight: 6, borderRadius: BorderRadius.circular(3)),
        const SizedBox(height: 4),
        Text('Readiness $readiness% · ${plan['sessionsDone']} of ${plan['sessionsTotal']} sessions done'),
        if (next != null && plan['past'] != true) ...[
          const SizedBox(height: 4),
          Text('Next: ${next['when']} · ${next['kind']}'),
        ],
      ],
    );
    if (highlight) return PlumCard(onTap: onTap, child: content);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.all(16), child: content)),
    );
  }
}
