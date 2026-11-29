import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';


import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/domain/models.dart';
import '../data/cv_repository.dart';

/// Paste a job post, see how well the CV matches, accept suggestions, optionally improve the wording with AI, and save
/// a tailored copy. The original CV is not changed.
class TailorScreen extends ConsumerStatefulWidget {
  const TailorScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<TailorScreen> createState() => _TailorScreenState();
}

class _TailorScreenState extends ConsumerState<TailorScreen> with SubmitState {
  final _title = TextEditingController();
  final _company = TextEditingController();
  final _post = TextEditingController();

  Json? _analysis;
  List<Json> _changes = [];
  int _before = 0;
  int _after = 0;
  List<String> _gaps = [];
  Json? _trial;
  bool _aiDone = false;

  CvRepository get _repo => ref.read(cvRepositoryProvider);

  Json get _job => {'jobTitle': _title.text.trim(), 'company': _company.text.trim(), 'jobPost': _post.text.trim()};

  @override
  void dispose() {
    for (final c in [_title, _company, _post]) {
      c.dispose();
    }
    super.dispose();
  }

  void _analyse() {
    if (_post.text.trim().length < 40) {
      setState(() => error = 'Paste the job post first, including the list of technologies.');
      return;
    }
    submit(() async {
      final result = await _repo.analyse(widget.id, _job);
      if (!mounted) return;
      setState(() {
        _analysis = result;
        _changes = listOf(result['changes'], (j) => j);
        _before = result['before'] as int;
        _after = result['after'] as int;
        _gaps = [for (final g in result['gaps'] as List) g as String];
        _trial = result['trial'] as Json?;
        _aiDone = false;
      });
    });
  }

  /// Asks the server how the match looks with these choices.
  Future<void> _review(List<Json> changes, {String? claim}) => submit(() async {
        final result = await _repo.review(widget.id, _job, changes, claim: claim);
        if (!mounted) return;
        setState(() {
          _changes = listOf(result['changes'], (j) => j);
          _after = result['after'] as int;
          _gaps = [for (final g in result['gaps'] as List) g as String];
        });
      });

  void _setStatus(Json change, String status) => _review([
        for (final c in _changes) c['id'] == change['id'] ? {...c, 'status': status} : c,
      ]);

  void _acceptAll() => _review([
        for (final c in _changes) c['status'] == 'pending' ? {...c, 'status': 'accepted'} : c,
      ]);

  void _improve() => submit(() async {
        final confirmed = <String>{
          for (final c in _changes)
            if (c['kind'] == 'add-skills' && c['status'] == 'accepted')
              for (final s in c['skills'] as List? ?? const []) s as String,
        };
        final result = await _repo.rewrite(
          widget.id,
          _job,
          [for (final k in _analysis!['keywords'] as List) k as String],
          confirmed.toList(),
        );
        if (!mounted) return;
        setState(() {
          _changes = [
            ..._changes.where((c) => !(c['id'] as String).startsWith('ai-')),
            ...listOf(result['changes'], (j) => j),
          ];
          _trial = result['trial'] as Json? ?? _trial;
          _aiDone = true;
          success = result['message'] as String?;
        });
      });

  void _save() => submit(() async {
        final id = await _repo.apply(widget.id, _job, _changes);
        if (!mounted) return;
        ref
          ..invalidate(cvListProvider)
          ..invalidate(cvHistoryProvider);
        context.pushReplacement(Routes.cvEdit(id));
      });

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _analysis == null,
        onPopInvokedWithResult: (didPop, _) {
          // back from the suggestions returns to the job post
          if (!didPop) {
            setState(() {
              _analysis = null;
              error = null;
              success = null;
            });
          }
        },
        child: Scaffold(
          appBar: AppBar(title: Text(_analysis == null ? 'Tailor to a job' : 'Review suggestions')),
          body: PageList(
            key: ValueKey(_analysis == null),
            children: _analysis == null ? _form() : _suggestions(),
          ),
        ),
      );

  List<Widget> _form() => [
        const Text('Paste a job post to see how well this CV matches it.'),
        const SizedBox(height: 16),
        TextField(controller: _title, decoration: const InputDecoration(labelText: 'Job title')),
        const SizedBox(height: 12),
        TextField(controller: _company, decoration: const InputDecoration(labelText: 'Company')),
        const SizedBox(height: 12),
        TextField(
          controller: _post,
          minLines: 8,
          maxLines: 16,
          maxLength: 15000,
          decoration: const InputDecoration(labelText: 'Job post', alignLabelWithHint: true),
        ),
        Messages(error: error),
        SubmitButton(label: 'Analyse', busy: busy, onPressed: _analyse),
      ];

  List<Widget> _suggestions() {
    final theme = Theme.of(context);
    final allowed = _trial == null || _trial!['allowed'] != false;
    final canRewrite = _analysis!['canRewrite'] == true;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Text('Job match'),
              Text('$_before% → $_after%', style: theme.textTheme.headlineMedium),
              LinearProgressIndicator(value: _after / 100, minHeight: 8, borderRadius: BorderRadius.circular(4)),
              if ((_analysis!['excluded'] as List).isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Ignored because the post says they are not needed: ${(_analysis!['excluded'] as List).join(', ')}'),
              ],
            ],
          ),
        ),
      ),
      if (_gaps.isNotEmpty) ...[
        const SectionTitle('Asked for, but not on your CV'),
        const Text('Tap a skill only if you really have it.'),
        Wrap(
          spacing: 8,
          children: [
            for (final g in _gaps)
              ActionChip(
                avatar: const Icon(Icons.add),
                label: Text(g),
                onPressed: busy ? null : () => _review(_changes, claim: g),
              ),
          ],
        ),
      ],
      const SectionTitle('Suggestions'),
      if (_changes.isEmpty) const Text('Nothing to change without AI.'),
      if (_changes.any((c) => c['status'] == 'pending'))
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(onPressed: busy ? null : _acceptAll, child: const Text('Accept all')),
        ),
      for (final c in _changes) Padding(padding: const EdgeInsets.only(bottom: 8), child: _change(c)),
      const SizedBox(height: 8),
      Messages(error: error, success: success),
      if (canRewrite && !_aiDone)
        OutlinedButton.icon(
          onPressed: busy || !allowed ? null : _improve,
          icon: const Icon(Icons.auto_awesome),
          label: Text(!allowed ? 'Free AI trial used' : 'Improve wording with AI'),
        ),
      const SizedBox(height: 12),
      SubmitButton(label: 'Save tailored CV', busy: busy, onPressed: _save),
    ];
  }

  Widget _change(Json c) {
    final status = c['status'] as String;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${c['section']}', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('${c['oldText']}', style: const TextStyle(decoration: TextDecoration.lineThrough)),
            Text('${c['newText']}'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.end,
              children: [
                ChoiceChip(
                  label: const Text('Accept'),
                  selected: status == 'accepted',
                  onSelected: busy ? null : (v) => _setStatus(c, v ? 'accepted' : 'pending'),
                ),
                ChoiceChip(
                  label: const Text('Skip'),
                  selected: status == 'skipped',
                  onSelected: busy ? null : (v) => _setStatus(c, v ? 'skipped' : 'pending'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
