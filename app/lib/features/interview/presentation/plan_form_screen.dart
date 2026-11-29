import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/domain/models.dart';
import '../data/interview_repository.dart';

const _zones = [
  'Asia/Beirut', 'Asia/Dubai', 'Asia/Riyadh', 'Africa/Cairo', 'Europe/London', 'Europe/Paris', 'Europe/Berlin',
  'America/New_York', 'America/Chicago', 'America/Los_Angeles',
];

const _days = {
  'mon': 'Monday', 'tue': 'Tuesday', 'wed': 'Wednesday', 'thu': 'Thursday', 'fri': 'Friday', 'sat': 'Saturday',
  'sun': 'Sunday',
};

const _types = {
  'technical': ('Technical', 'Concepts, code and real situations'),
  'behavioral': ('Behavioral', 'Team work, ownership, how you handle things'),
  'hr': ('HR', 'Motivation, salary, notice period, why this company'),
};

String _two(int n) => n.toString().padLeft(2, '0');
String _dateText(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
String _timeText(TimeOfDay t) => '${_two(t.hour)}:${_two(t.minute)}';
TimeOfDay _timeOf(String s) => TimeOfDay(hour: int.parse(s.substring(0, 2)), minute: int.parse(s.substring(3)));

/// A new plan (job post, interview, free time) or, with [planId], a new date and free hours for an existing one.
class PlanFormScreen extends ConsumerStatefulWidget {
  const PlanFormScreen({super.key, this.planId});

  final String? planId;

  @override
  ConsumerState<PlanFormScreen> createState() => _PlanFormScreenState();
}

class _PlanFormScreenState extends ConsumerState<PlanFormScreen> with SubmitState {
  final _post = TextEditingController();
  final _title = TextEditingController();
  final _company = TextEditingController();

  late final bool _editing = widget.planId != null;
  late int _step = _editing ? 2 : 1;
  DateTime? _date;
  TimeOfDay _time = const TimeOfDay(hour: 10, minute: 0);
  String _zone = 'Asia/Beirut';
  final _chosen = <String>{'technical', 'behavioral'};

  /// Day -> list of {from, to}.
  final Map<String, List<Json>> _hours = {};
  bool _links = true;
  Json? _preview;
  String? _previewError;
  Timer? _debounce;
  int _previewRequest = 0;
  bool _loading = false;
  String? _loadError;

  InterviewRepository get _repo => ref.read(interviewRepositoryProvider);

  @override
  void initState() {
    super.initState();
    if (_editing) _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_post, _title, _company]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final edit = (await _repo.plan(widget.planId!))['edit'] as Json;
      if (!mounted) return;
      setState(() {
        _date = DateTime.parse(edit['date'] as String);
        _time = _timeOf(edit['time'] as String);
        _zone = edit['timezone'] as String;
        _links = edit['linkLessons'] == true;
        (edit['availability'] as Json).forEach((day, list) {
          _hours[day] = [for (final h in list as List) {...h as Json}];
        });
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Json get _when => {
        'date': _date == null ? '' : _dateText(_date!),
        'time': _timeText(_time),
        'timezone': _zone,
        'availability': _hours,
      };

  /// "You have 14 h in 9 sessions", asked from the server a moment after the last change.
  void _refreshPreview() {
    _debounce?.cancel();
    final request = ++_previewRequest;
    if (_date == null || _hours.isEmpty) {
      setState(() {
        _preview = null;
        _previewError = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      try {
        final result = await _repo.preview({..._when, 'planId': ?widget.planId});
        if (mounted && request == _previewRequest) {
          setState(() {
            _preview = result;
            _previewError = null;
          });
        }
      } on ApiException catch (e) {
        if (mounted && request == _previewRequest) {
          setState(() {
            _preview = null;
            _previewError = e.message;
          });
        }
      }
    });
  }

  void _next() {
    String? problem;
    if (_step == 1 && _post.text.trim().length < 200) problem = 'Paste the full job post (at least 200 characters).';
    if (_step == 2 && _date == null) problem = 'Pick the date and time of your interview.';
    if (_step == 2 && !_editing && _chosen.isEmpty) problem = 'Pick at least one interview type.';
    setState(() {
      error = problem;
      if (problem == null) _step++;
    });
    if (problem == null && _step == 3) _refreshPreview();
  }

  void _send() {
    if (_hours.isEmpty) {
      setState(() => error = 'Add at least one time you are free.');
      return;
    }
    submit(() async {
      var id = widget.planId;
      if (id == null) {
        id = await _repo.create({
          ..._when,
          'jobPost': _post.text.trim(),
          'jobTitle': _title.text.trim(),
          'company': _company.text.trim(),
          'interviewTypes': _chosen.toList(),
          'linkLessons': _links,
        });
      } else {
        await _repo.rebuild(id, {..._when, 'linkLessons': _links});
      }
      if (!mounted) return;
      ref
        ..invalidate(interviewsProvider)
        ..invalidate(interviewPlanProvider(id));
      if (_editing) {
        context.pop();
      } else {
        context.pushReplacement(Routes.interviewPlan(id));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final first = _editing ? 2 : 1;
    return PopScope(
      canPop: _step == first && !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) {
          setState(() {
            _step--;
            error = null;
          });
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_editing ? 'Change plan' : 'New interview')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
                ? ErrorView(message: _loadError!, onRetry: _load)
                : PageList(
                    key: ValueKey(_step),
                    children: [
                      ...switch (_step) { 1 => _jobStep(), 2 => _whenStep(), _ => _timeStep() },
                      const SizedBox(height: 16),
                      Messages(error: error),
                      if (_step < 3)
                        FilledButton(onPressed: _next, child: const Text('Next'))
                      else
                        SubmitButton(label: _editing ? 'Update my plan' : 'Make my plan', busy: busy, onPressed: _send),
                      if (busy)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                            'Reading the job post and planning your sessions. This takes a minute or two: keep this '
                            'screen open.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
      ),
    );
  }

  List<Widget> _jobStep() => [
        const Text('Paste the job post. We read it to find what the interview will test and the questions you are most '
            'likely to get.'),
        const SizedBox(height: 12),
        TextField(
          controller: _post,
          minLines: 8,
          maxLines: 16,
          maxLength: 8000,
          decoration: const InputDecoration(labelText: 'Job post', alignLabelWithHint: true),
        ),
        TextField(controller: _title, maxLength: 120, decoration: const InputDecoration(labelText: 'Job title (optional)')),
        TextField(controller: _company, maxLength: 120, decoration: const InputDecoration(labelText: 'Company (optional)')),
      ];

  List<Widget> _whenStep() => [
        const SectionTitle('When is the interview?'),
        OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Text(_date == null ? 'Pick a date' : MaterialLocalizations.of(context).formatFullDate(_date!)),
          onPressed: () async {
            final today = DateUtils.dateOnly(DateTime.now());
            final current = _date;
            final picked = await showDatePicker(
              context: context,
              firstDate: today,
              lastDate: today.add(const Duration(days: 90)),
              initialDate: current == null || current.isBefore(today) ? today.add(const Duration(days: 7)) : current,
            );
            if (picked != null) setState(() => _date = picked);
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.schedule),
          label: Text(_timeText(_time)),
          onPressed: () async {
            final picked = await showTimePicker(context: context, initialTime: _time);
            if (picked != null) setState(() => _time = picked);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _zone,
          decoration: const InputDecoration(labelText: 'Time zone'),
          items: [
            for (final z in <String>{_zone, ..._zones})
              DropdownMenuItem(value: z, child: Text(z.replaceAll('_', ' '))),
          ],
          onChanged: (v) => _zone = v ?? _zone,
        ),
        if (!_editing) ...[
          const SectionTitle('What will they ask?'),
          for (final t in _types.entries)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.value.$1),
              subtitle: Text(t.value.$2),
              value: _chosen.contains(t.key),
              onChanged: (v) => setState(() => v! ? _chosen.add(t.key) : _chosen.remove(t.key)),
            ),
        ],
      ];

  List<Widget> _timeStep() => [
        Text('When can you prepare each week? We plan your sessions into these hours, in ${_zone.replaceAll('_', ' ')}.'),
        const SizedBox(height: 8),
        for (final day in _days.entries) _dayRow(day.key, day.value),
        const SizedBox(height: 12),
        if (_preview != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_preview!['sessions'] == 0
                  ? 'None of these hours fall before your interview. We keep the last 2 hours before it free.'
                  : _preview!['lessThanADay'] == true
                      ? 'Your interview is less than a day away: you will get one crash session with the must-know points.'
                      : 'You have ${_preview!['time']} to prepare, in ${_preview!['sessions']} '
                          'session${_preview!['sessions'] == 1 ? '' : 's'}.'),
            ),
          ),
        if (_previewError != null) Messages(error: _previewError),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Link me to DevLearn lessons'),
          value: _links,
          onChanged: (v) => setState(() => _links = v),
        ),
      ];

  /// Picks one free range of a day.
  Future<void> _addHours(String day) async {
    final from = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 18, minute: 0),
      helpText: 'Free from',
    );
    if (from == null || !mounted) return;
    final to = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: (from.hour + 2) % 24, minute: from.minute),
      helpText: 'Free until',
    );
    if (to == null || !mounted || to == from) return;
    setState(() => (_hours[day] ??= []).add({'from': _timeText(from), 'to': _timeText(to)}));
    _refreshPreview();
  }

  Widget _dayRow(String day, String name) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(name),
        subtitle: Wrap(
          spacing: 8,
          children: [
            for (final h in _hours[day] ?? const <Json>[])
              InputChip(
                label: Text('${h['from']} – ${h['to']}'),
                onDeleted: () {
                  setState(() {
                    _hours[day]!.remove(h);
                    if (_hours[day]!.isEmpty) _hours.remove(day);
                  });
                  _refreshPreview();
                },
              ),
          ],
        ),
        trailing: IconButton(tooltip: 'Add free time on $name', icon: const Icon(Icons.add), onPressed: () => _addHours(day)),
      );
}
