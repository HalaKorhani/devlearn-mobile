import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/domain/models.dart';
import '../data/cv_repository.dart';
import 'cv_editor_controller.dart';
import 'cv_section_screen.dart';

const cvSections = {
  'personal': ('Personal details', Icons.person_outline),
  'summary': ('Summary', Icons.notes),
  'experience': ('Experience', Icons.work_outline),
  'education': ('Education', Icons.school_outlined),
  'projects': ('Projects', Icons.folder_outlined),
  'skills': ('Skills', Icons.star_outline),
  'languages': ('Languages', Icons.translate),
};

/// What each ATS check looks at, in words.
const _checks = {
  'contact_info': 'Contact details',
  'summary_length': 'Summary length',
  'experience_bullets': 'Experience bullets',
  'education': 'Education',
  'skills_section': 'Skills section',
  'quantified_results': 'Numbers in results',
  'single_column': 'One-column layout',
  'keyword_match': 'Job keywords',
};

String checkLabel(String rule) => _checks[rule] ?? rule.replaceAll('_', ' ');

class CvEditorScreen extends ConsumerStatefulWidget {
  const CvEditorScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<CvEditorScreen> createState() => _CvEditorScreenState();
}

class _CvEditorScreenState extends ConsumerState<CvEditorScreen> {
  CvEditorController? _editor;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _editor?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final repo = ref.read(cvRepositoryProvider);
      final data = await repo.get(widget.id);
      if (!mounted) return;
      final old = _editor;
      setState(() => _editor = CvEditorController(repo, widget.id, data));
      old?.dispose();
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Saves first, so the preview and the tailoring see the latest text.
  Future<void> _then(String route) async {
    if (!await _editor!.saveNow()) {
      if (mounted) _say(_editor!.error ?? 'Save the CV first.');
      return;
    }
    if (!mounted) return;
    ref.invalidate(cvProvider(widget.id));
    await context.push(route);
  }

  Future<void> _template(String slug) async {
    final editor = _editor!;
    if (!await editor.saveNow()) {
      if (mounted) _say(editor.error ?? 'Save the CV first.');
      return;
    }
    try {
      await ref.read(cvRepositoryProvider).setTemplate(widget.id, slug);
      if (mounted) await _load(); // the score depends on the template
    } on ApiException catch (e) {
      if (mounted) _say(e.message);
    }
  }

  /// Leaving saves what is pending; if that fails, the learner chooses.
  Future<void> _leave() async {
    final editor = _editor;
    if (editor == null || await editor.saveNow()) {
      if (mounted) context.pop();
      return;
    }
    if (!mounted) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: Text(editor.error ?? 'Your last changes are not saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    if (leave == true && mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final editor = _editor;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: editor == null
          ? Scaffold(
              appBar: AppBar(title: const Text('CV')),
              body: _loadError == null
                  ? const Center(child: CircularProgressIndicator())
                  : ErrorView(message: _loadError!, onRetry: _load),
            )
          : ListenableBuilder(listenable: editor, builder: (context, _) => _page(context, editor)),
    );
  }

  Widget _page(BuildContext context, CvEditorController editor) {
    final templates = ref.watch(cvTemplatesProvider).valueOrNull ?? const <Json>[];
    final ats = editor.ats;
    final checks = listOf(ats['checks'], (j) => j);
    return Scaffold(
      appBar: AppBar(
        title: Text(editor.cv['name'] as String),
        actions: [
          IconButton(
            tooltip: 'Preview PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => _then(Routes.cvPreview(widget.id)),
          ),
        ],
      ),
      body: PageList(
        children: [
          _status(editor),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              shape: const Border(),
              leading: CircleAvatar(child: Text('${ats['score']}')),
              title: const Text('ATS score'),
              subtitle: const Text('How well hiring software can read this CV'),
              children: [
                for (final c in checks)
                  if (c['score'] != null)
                    ListTile(
                      dense: true,
                      leading: Icon((c['score'] as num) >= 1 ? Icons.check_circle : Icons.error_outline),
                      title: Text(checkLabel(c['rule'] as String)),
                      subtitle: c['tip'] == null || (c['score'] as num) >= 1 ? null : Text('${c['tip']}'),
                      trailing: Text('${((c['score'] as num) * 100).round()}%'),
                    ),
              ],
            ),
          ),
          const SectionTitle('Sections'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final e in cvSections.entries)
                  ListTile(
                    leading: Icon(e.value.$2),
                    title: Text(e.value.$1),
                    trailing: Icon(
                      editor.completion[e.key] == true ? Icons.check_circle : Icons.radio_button_unchecked,
                      semanticLabel: editor.completion[e.key] == true ? 'Complete' : 'Not complete',
                    ),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => CvSectionScreen(editor: editor, section: e.key),
                    )),
                  ),
              ],
            ),
          ),
          const SectionTitle('Template'),
          Wrap(
            spacing: 8,
            children: [
              for (final t in templates)
                ChoiceChip(
                  label: Text(t['name'] as String),
                  selected: editor.template == t['slug'],
                  onSelected: (_) => _template(t['slug'] as String),
                ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => _then(Routes.cvTailor(widget.id)),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('Tailor to a job'),
          ),
        ],
      ),
    );
  }

  Widget _status(CvEditorController editor) {
    if (editor.status == SaveStatus.conflict) {
      return Column(children: [
        Messages(error: editor.error),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: OutlinedButton(onPressed: _load, child: const Text('Reload')),
        ),
      ]);
    }
    if (editor.status == SaveStatus.error) return Messages(error: 'Not saved: ${editor.error}');
    final text = switch (editor.status) {
      SaveStatus.saving => 'Saving…',
      SaveStatus.dirty => 'Unsaved changes',
      _ => 'All changes saved',
    };
    return Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text));
  }
}
