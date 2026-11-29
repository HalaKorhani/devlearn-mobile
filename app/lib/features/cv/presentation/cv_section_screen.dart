import 'package:flutter/material.dart';

import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/domain/models.dart';
import 'cv_editor_controller.dart';
import 'cv_editor_screen.dart';

/// A field bound to one value of the CV.
class _Field extends StatelessWidget {
  const _Field(this.editor, this.map, this.name, this.label, {this.lines = 1, this.hint, this.keyboard});

  final CvEditorController editor;
  final Json map;
  final String name, label;
  final int lines;
  final String? hint;
  final TextInputType? keyboard;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: map[name] as String? ?? '',
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 6,
          keyboardType: keyboard ?? (lines > 1 ? TextInputType.multiline : null),
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: label, hintText: hint, alignLabelWithHint: true),
          onChanged: (v) {
            map[name] = v;
            editor.changed();
          },
        ),
      );
}

class CvSectionScreen extends StatefulWidget {
  const CvSectionScreen({super.key, required this.editor, required this.section});

  final CvEditorController editor;
  final String section;

  @override
  State<CvSectionScreen> createState() => _CvSectionScreenState();
}

class _CvSectionScreenState extends State<CvSectionScreen> {
  CvEditorController get editor => widget.editor;
  int _added = 0;
  final _entry = TextEditingController();

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  /// A change that adds or removes a row, so the screen must rebuild.
  void _change(VoidCallback change) {
    setState(change);
    editor.changed();
  }

  String _newId(String prefix) => '$prefix-new-${DateTime.now().microsecondsSinceEpoch}-${_added++}';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(cvSections[widget.section]!.$1)),
        // the save state stays visible while typing
        body: Column(
          children: [
            ListenableBuilder(
              listenable: editor,
              builder: (_, _) => switch (editor.status) {
                SaveStatus.error || SaveStatus.conflict => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Messages(error: editor.error),
                  ),
                SaveStatus.saving => const LinearProgressIndicator(),
                _ => const SizedBox.shrink(),
              },
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _fields()),
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  List<Widget> _fields() {
    switch (widget.section) {
      case 'personal':
        final p = editor.person;
        return [
          _Field(editor, p, 'firstName', 'First name'),
          _Field(editor, p, 'lastName', 'Last name'),
          _Field(editor, p, 'jobTitle', 'Job title'),
          _Field(editor, p, 'email', 'Email', keyboard: TextInputType.emailAddress),
          _Field(editor, p, 'phone', 'Phone', keyboard: TextInputType.phone),
          _Field(editor, p, 'location', 'Location'),
          _Field(editor, p, 'links', 'Links', hint: 'github.com/you · linkedin.com/in/you'),
        ];
      case 'summary':
        return [_Field(editor, editor.cv, 'summary', 'Summary', lines: 6, hint: 'Two to four sentences about you')];
      case 'experience':
        return _entries('experiences', 'Add experience', 'e',
            () => {'title': '', 'company': '', 'location': '', 'period': '', 'bullets': ['']}, (e) => [
                  _Field(editor, e, 'title', 'Job title'),
                  _Field(editor, e, 'company', 'Company'),
                  _Field(editor, e, 'location', 'Location'),
                  _Field(editor, e, 'period', 'Period', hint: 'Jan 2024 – Present'),
                  ..._bullets(e),
                ]);
      case 'education':
        return _entries('educations', 'Add education', 'ed', () => {'degree': '', 'school': '', 'period': '', 'gpa': ''},
            (e) => [
                  _Field(editor, e, 'degree', 'Degree'),
                  _Field(editor, e, 'school', 'School'),
                  _Field(editor, e, 'period', 'Years', hint: '2020 – 2024'),
                  _Field(editor, e, 'gpa', 'GPA (optional)'),
                ]);
      case 'projects':
        return _entries('projects', 'Add project', 'p', () => {'name': '', 'description': '', 'tech': <dynamic>[]},
            (e) => [
                  _Field(editor, e, 'name', 'Project name'),
                  _Field(editor, e, 'description', 'Description', lines: 2),
                  _TechField(editor: editor, project: e),
                ]);
      case 'skills':
        final suggested = [
          for (final s in editor.cv['suggestedSkills'] as List? ?? const [])
            if (!editor.section('skills').contains(s)) s as String
        ];
        return [
          ..._chips('skills', 'Add a skill'),
          if (suggested.isNotEmpty) ...[
            const SectionTitle('Earned in your quizzes'),
            Wrap(
              spacing: 8,
              children: [
                for (final s in suggested)
                  ActionChip(
                    avatar: const Icon(Icons.add),
                    label: Text(s),
                    onPressed: () => _change(() => editor.section('skills').add(s)),
                  ),
              ],
            ),
          ],
        ];
      default:
        return _chips('languages', 'Add a language');
    }
  }

  List<Widget> _entries(
    String key,
    String addLabel,
    String prefix,
    Json Function() empty,
    List<Widget> Function(Json entry) fields,
  ) {
    final list = editor.section(key);
    return [
      for (final item in list)
        Padding(
          // keyed by the entry, so removing one does not shuffle the others' text
          key: ValueKey((item as Json)['id']),
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...fields(item),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remove'),
                      onPressed: () => _change(() => list.remove(item)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      OutlinedButton.icon(
        icon: const Icon(Icons.add),
        label: Text(addLabel),
        onPressed: () => _change(() => list.add(<String, dynamic>{'id': _newId(prefix), ...empty()})),
      ),
    ];
  }

  List<Widget> _bullets(Json experience) {
    final bullets = experience['bullets'] as List<dynamic>;
    return [
      for (var i = 0; i < bullets.length; i++)
        Row(
          key: ValueKey('${experience['id']}-$i-${bullets.length}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextFormField(
                  initialValue: bullets[i] as String,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: 'What you did (${i + 1})'),
                  onChanged: (v) {
                    bullets[i] = v;
                    editor.changed();
                  },
                ),
              ),
            ),
            IconButton(
              tooltip: 'Remove line',
              icon: const Icon(Icons.close),
              onPressed: () => _change(() => bullets.removeAt(i)),
            ),
          ],
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Add line'),
          onPressed: () => _change(() => bullets.add('')),
        ),
      ),
    ];
  }

  List<Widget> _chips(String key, String label) {
    final list = editor.section(key);
    void add() {
      final value = _entry.text.trim();
      _entry.clear();
      if (value.isEmpty || list.contains(value)) return;
      _change(() => list.add(value));
    }

    return [
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _entry,
              onSubmitted: (_) => add(),
              decoration: InputDecoration(labelText: label),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(tooltip: 'Add', onPressed: add, icon: const Icon(Icons.add)),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: [for (final s in list) InputChip(label: Text(s as String), onDeleted: () => _change(() => list.remove(s)))],
      ),
    ];
  }
}

/// The technologies of a project, typed as "Dart, Firebase".
class _TechField extends StatelessWidget {
  const _TechField({required this.editor, required this.project});

  final CvEditorController editor;
  final Json project;

  @override
  Widget build(BuildContext context) => TextFormField(
        initialValue: (project['tech'] as List).join(', '),
        decoration: const InputDecoration(labelText: 'Technologies', hintText: 'Dart, Firebase'),
        onChanged: (v) {
          project['tech'] = <dynamic>{for (final t in v.split(',')) if (t.trim().isNotEmpty) t.trim()}.toList();
          editor.changed();
        },
      );
}
