import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../learning/domain/models.dart';

/// The line above the question box: how many questions are left (as on the website).
String tutorAllowance(Json s) {
  final remaining = s['remaining'] as int?;
  if (remaining == null) return 'Unlimited questions';
  if (s['period'] == 'day') {
    final limit = s['daily_limit'] as int;
    return '$remaining of $limit question${limit == 1 ? '' : 's'} left today';
  }
  if (remaining == 0) return 'No free questions left';
  return remaining == 1 ? '1 free question' : '$remaining free questions';
}

/// Shown instead of the box when no question is left. No purchase link: app stores do not allow outside payments.
String? tutorOutOfQuestions(Json? s) {
  if (s == null || s['can_ask'] == true) return null;
  return s['period'] == 'day'
      ? "You've used today's tutor questions. They come back tomorrow."
      : "You've used your free tutor question.";
}

/// The AI tutor for one lesson: this lesson's conversation, the questions left, and the question box.
class TutorScreen extends ConsumerStatefulWidget {
  const TutorScreen({super.key, required this.lessonId});

  final String lessonId;

  @override
  ConsumerState<TutorScreen> createState() => _TutorScreenState();
}

class _TutorScreenState extends ConsumerState<TutorScreen> {
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <Json>[];
  Json? _status;
  bool _loaded = false;
  bool _sending = false;
  String? _loadError;
  String? _error;
  String? _pending; // the question being answered

  String get _path => '/lessons/${widget.lessonId}/tutor';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final data = (await ref.read(apiClientProvider).get(_path)).map;
      if (!mounted) return;
      setState(() {
        _status = data['status'] as Json?;
        _messages
          ..clear()
          ..addAll(listOf(data['messages'], (j) => j));
        _loaded = true;
      });
      _toEnd();
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  Future<void> _send() async {
    final question = _draft.text.trim();
    if (question.isEmpty || _sending || _status?['can_ask'] == false) return;
    setState(() {
      _sending = true;
      _error = null;
      _pending = question;
      _draft.clear();
    });
    _toEnd();
    try {
      final data = (await ref
              .read(apiClientProvider)
              // the AI can take a while to answer
              .post(_path, body: {'question': question}, timeout: const Duration(seconds: 150)))
          .map;
      if (!mounted) return;
      setState(() {
        _messages
          ..add(data['question'] as Json)
          ..add(data['answer'] as Json);
        _status = data['status'] as Json?;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      // the question was not answered: put it back, and ask how many are left now
      _draft.text = question;
      setState(() => _error = e.message);
      try {
        final data = (await ref.read(apiClientProvider).get(_path)).map;
        if (mounted) setState(() => _status = data['status'] as Json?);
      } on ApiException {
        // keep what we have
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _pending = null;
        });
        _toEnd();
      }
    }
  }

  Future<void> _rate(Json message, bool helpful) async {
    final before = message['helpful'] as bool?;
    final next = before == helpful ? null : helpful;
    setState(() => message['helpful'] = next);
    try {
      await ref.read(apiClientProvider).put('/tutor/messages/${message['id']}/rating', body: {'helpful': next});
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => message['helpful'] = before);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final out = tutorOutOfQuestions(_status);
    return Scaffold(
      appBar: AppBar(title: const Text('AI tutor')),
      body: _loadError != null
          ? ErrorView(message: _loadError!, onRetry: _load)
          : !_loaded
              ? const Center(child: CircularProgressIndicator())
              : SafeArea(
                  child: Column(
                    children: [
                      if (_status != null) Chip(label: Text(tutorAllowance(_status!))),
                      Expanded(
                        child: ListView(
                          controller: _scroll,
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (_messages.isEmpty && _pending == null && out == null)
                              const Text(
                                'Ask anything about this lesson. The tutor knows the lesson and its exercise, '
                                'and gives hints before answers.',
                                textAlign: TextAlign.center,
                              ),
                            for (final m in _messages) _bubble(context, m),
                            if (_pending != null) ...[
                              _bubble(context, {'role': 'user', 'content': _pending}),
                              const Padding(padding: EdgeInsets.all(8), child: Text('The tutor is thinking…')),
                            ],
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Messages(error: _error),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: out != null
                            ? Text(out, textAlign: TextAlign.center)
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _draft,
                                      minLines: 1,
                                      maxLines: 4,
                                      maxLength: 2000,
                                      textCapitalization: TextCapitalization.sentences,
                                      decoration: const InputDecoration(hintText: 'Your question', counterText: ''),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton.filled(
                                    tooltip: 'Send',
                                    onPressed: _sending ? null : _send,
                                    icon: const Icon(Icons.send),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _bubble(BuildContext context, Json m) {
    final mine = m['role'] == 'user';
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 560),
        margin: EdgeInsets.only(bottom: 10, left: mine ? 40 : 0, right: mine ? 0 : 40),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: mine ? scheme.primary.withValues(alpha: 0.15) : scheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText('${m['content']}'),
            if (!mine && m['id'] != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final helpful in [true, false])
                    IconButton(
                      tooltip: helpful ? 'Helpful' : 'Not helpful',
                      iconSize: 18,
                      isSelected: m['helpful'] == helpful,
                      icon: Icon(helpful ? Icons.thumb_up_outlined : Icons.thumb_down_outlined),
                      selectedIcon: Icon(helpful ? Icons.thumb_up : Icons.thumb_down),
                      onPressed: () => _rate(m, helpful),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
