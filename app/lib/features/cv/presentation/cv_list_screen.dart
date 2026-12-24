import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/plum.dart';
import '../../home/presentation/career_switcher.dart';
import '../../home/presentation/text_dialog.dart';
import '../../learning/domain/models.dart';
import '../data/cv_repository.dart';

class CvListScreen extends ConsumerStatefulWidget {
  const CvListScreen({super.key});

  @override
  ConsumerState<CvListScreen> createState() => _CvListScreenState();
}

class _CvListScreenState extends ConsumerState<CvListScreen> {
  bool _working = false;

  CvRepository get _repo => ref.read(cvRepositoryProvider);

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Runs one change, shows what happened and reloads the list.
  Future<void> _run(Future<String?> Function() action) async {
    setState(() => _working = true);
    try {
      final message = await action();
      if (mounted && message != null) _say(message);
    } on ApiException catch (e) {
      if (mounted) _say(e.message);
    } finally {
      if (mounted) {
        setState(() => _working = false);
        ref
          ..invalidate(cvListProvider)
          ..invalidate(cvProvider);
      }
    }
  }

  Future<void> _open(String route) async {
    await context.push(route);
    if (mounted) ref.invalidate(cvListProvider);
  }

  Future<void> _create() async {
    final result = await showDialog<(String, String, String?)>(context: context, builder: (_) => const _NewCvDialog());
    if (result == null || !mounted) return;
    String? id;
    await _run(() async {
      id = await _repo.create(result.$1, result.$2, result.$3);
      return null;
    });
    if (id != null && mounted) await _open(Routes.cvEdit(id!));
  }

  Future<void> _import() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf']);
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (bytes.length > 5 * 1024 * 1024) {
      _say('This file is larger than 5 MB. Please choose a smaller PDF.');
      return;
    }
    String? id;
    await _run(() async {
      final result = await _repo.importPdf(bytes, file.name);
      id = result['id'] as String;
      final unread = result['unreadDates'] as int? ?? 0;
      return unread > 0 ? 'Imported. Check the dates: $unread could not be read.' : 'Imported. Check each section.';
    });
    if (id != null && mounted) await _open(Routes.cvEdit(id!));
  }

  Future<void> _rename(Json cv) async {
    final name = await askText(context, title: 'Rename CV', label: 'Name', initial: cv['name'] as String);
    if (name == null || name.isEmpty) return;
    await _run(() async {
      await _repo.rename(cv['id'] as String, name);
      return 'Renamed.';
    });
  }

  Future<void> _delete(Json cv) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this CV?'),
        content: Text('"${cv['name']}" will be deleted here and on the website. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure == true) await _run(() => _repo.delete(cv['id'] as String));
  }

  @override
  Widget build(BuildContext context) {
    final cvs = ref.watch(cvListProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Career'),
        bottom: const CareerSwitcher(Routes.cv),
        actions: [
          IconButton(
            tooltip: 'Import a PDF',
            icon: const Icon(Icons.upload_file_outlined),
            onPressed: _working ? null : _import,
          ),
          IconButton(
            tooltip: 'Tailoring history',
            icon: const Icon(Icons.history),
            onPressed: () => context.push(Routes.cvHistory),
          ),
        ],
      ),
      // an empty list has its own button
      floatingActionButton: cvs.valueOrNull?.isEmpty ?? false
          ? null
          : FloatingActionButton.extended(
              onPressed: _working ? null : _create,
              icon: const Icon(Icons.add),
              label: const Text('New CV'),
            ),
      body: Column(
        children: [
          if (_working) const LinearProgressIndicator(),
          Expanded(
            child: AsyncView<List<Json>>(
              value: cvs,
              onRetry: () => ref.invalidate(cvListProvider),
              builder: (items) => PageList(
                onRefresh: () => ref.refresh(cvListProvider.future),
                children: [
                  if (items.isEmpty)
                    EmptyState(
                      icon: Icons.description_outlined,
                      text: 'No CV yet. Create one, or import a PDF you already have.',
                      actions: [
                        FilledButton(onPressed: _working ? null : _create, child: const Text('New CV')),
                        OutlinedButton(onPressed: _working ? null : _import, child: const Text('Import a PDF')),
                      ],
                    ),
                  for (final cv in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: _card(cv)),
                  const SizedBox(height: 72),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(Json cv) {
    final id = cv['id'] as String;
    final score = cv['atsScore'] as int?;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        isThreeLine: true,
        onTap: () => _open(Routes.cvEdit(id)),
        leading: Semantics(
          label: 'ATS score',
          child: CircleAvatar(child: Text(score == null ? '–' : '$score')),
        ),
        title: Text(cv['isDefault'] == true ? '${cv['name']} · Default' : '${cv['name']}'),
        subtitle: Text([
          if ((cv['targetRole'] as String).isNotEmpty) cv['targetRole'],
          if (cv['tailoredFor'] != null) 'Tailored for ${cv['tailoredFor']}',
          '${cv['template']} · edited ${cv['updated']}',
        ].join('\n')),
        trailing: PopupMenuButton<String>(
          tooltip: 'CV actions',
          enabled: !_working,
          onSelected: (action) => switch (action) {
            'preview' => _open(Routes.cvPreview(id)),
            'tailor' => _open(Routes.cvTailor(id)),
            'rename' => _rename(cv),
            'duplicate' => _run(() => _repo.duplicate(id)),
            'default' => _run(() => _repo.setDefault(id)),
            _ => _delete(cv),
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'preview', child: Text('Preview PDF')),
            const PopupMenuItem(value: 'tailor', child: Text('Tailor to a job')),
            const PopupMenuItem(value: 'rename', child: Text('Rename')),
            const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
            if (cv['isDefault'] != true) const PopupMenuItem(value: 'default', child: Text('Make default')),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
    );
  }
}

class _NewCvDialog extends ConsumerStatefulWidget {
  const _NewCvDialog();

  @override
  ConsumerState<_NewCvDialog> createState() => _NewCvDialogState();
}

class _NewCvDialogState extends ConsumerState<_NewCvDialog> {
  final _name = TextEditingController(text: 'My CV');
  final _role = TextEditingController();
  String? _template;

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(cvTemplatesProvider).valueOrNull ?? const <Json>[];
    return AlertDialog(
      title: const Text('New CV'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _name, maxLength: 100, decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: _role, maxLength: 100, decoration: const InputDecoration(labelText: 'Target role (optional)')),
            Wrap(
              spacing: 8,
              children: [
                for (final t in templates)
                  ChoiceChip(
                    label: Text(t['name'] as String),
                    selected: (_template ?? templates.first['slug']) == t['slug'],
                    onSelected: (_) => setState(() => _template = t['slug'] as String),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isNotEmpty) Navigator.pop(context, (name, _role.text.trim(), _template));
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}
