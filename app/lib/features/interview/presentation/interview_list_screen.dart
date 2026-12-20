import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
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
      floatingActionButton: data.hasValue && canCreate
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
          return PageList(
            onRefresh: () => ref.refresh(interviewsProvider.future),
            children: [
              if (plans.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Have an interview coming? Paste the job post and get a practice plan that fits your free hours.',
                    textAlign: TextAlign.center,
                  ),
                ),
              if (!canCreate)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('The free plan includes 1 upcoming interview at a time.'),
                ),
              for (final p in plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _PlanCard(p, onTap: () => open(Routes.interviewPlan(p['id'] as String))),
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
  const _PlanCard(this.plan, {required this.onTap});

  final Json plan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final company = plan['company'] as String?;
    final next = plan['nextSession'] as Json?;
    final readiness = plan['readiness'] as int;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [plan['jobTitle'], company].nonNulls.join(' · '),
                style: theme.textTheme.titleMedium,
              ),
              Text('${plan['when']} · ${plan['typesLabel']}'),
              const SizedBox(height: 4),
              Text(
                plan['past'] == true
                    ? (plan['outcomeText'] as String? ?? 'How did it go?')
                    : countdownText(plan['countdown'] as Json),
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: readiness / 100, minHeight: 6, borderRadius: BorderRadius.circular(3)),
              const SizedBox(height: 4),
              Text('Readiness $readiness% · ${plan['sessionsDone']} of ${plan['sessionsTotal']} sessions done'),
              if (next != null && plan['past'] != true) ...[
                const SizedBox(height: 4),
                Text('Next: ${next['when']} · ${next['kind']}'),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
