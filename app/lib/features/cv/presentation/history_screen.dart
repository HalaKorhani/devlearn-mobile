import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../learning/domain/models.dart';
import '../data/cv_repository.dart';

class TailorHistoryScreen extends ConsumerWidget {
  const TailorHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(cvHistoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Tailoring history')),
      body: AsyncView<List<Json>>(
        value: history,
        onRetry: () => ref.invalidate(cvHistoryProvider),
        builder: (items) => PageList(
          onRefresh: () => ref.refresh(cvHistoryProvider.future),
          children: [
            if (items.isEmpty) const Text('You have not tailored a CV to a job yet.'),
            for (final item in items) Padding(padding: const EdgeInsets.only(bottom: 8), child: _card(context, item)),
          ],
        ),
      ),
    );
  }

  Widget _card(BuildContext context, Json item) {
    final title = [item['jobTitle'], item['company']].where((s) => s is String && s.isNotEmpty).join(' · ');
    final date = DateTime.tryParse('${item['createdAt']}')?.toLocal();
    final result = item['resultCvId'] as String?;
    final changes = listOf(item['changes'], (j) => j);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        title: Text(title.isEmpty ? 'Job post' : title),
        subtitle: Text([
          if (date != null) MaterialLocalizations.of(context).formatMediumDate(date),
          if (item['matchBefore'] != null) 'match ${item['matchBefore']}% → ${item['matchAfter']}%',
          'from ${item['sourceName']}',
        ].join(' · ')),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (final c in changes)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('${c['section']} (${c['status']}): ${c['newText']}'),
            ),
          if (result != null)
            OutlinedButton(onPressed: () => context.push(Routes.cvEdit(result)), child: const Text('Open the tailored CV'))
          else
            const Text('The tailored copy was deleted.'),
        ],
      ),
    );
  }
}
