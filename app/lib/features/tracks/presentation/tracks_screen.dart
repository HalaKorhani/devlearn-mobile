import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/plum.dart';
import '../../learning/data/learning_repository.dart';
import '../../learning/domain/models.dart';

/// The learner's own tracks, then the catalogue: search, filter by domain, and pages that load as you scroll.
class TracksScreen extends ConsumerStatefulWidget {
  const TracksScreen({super.key});

  @override
  ConsumerState<TracksScreen> createState() => _TracksScreenState();
}

class _TracksScreenState extends ConsumerState<TracksScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _debounce;

  String? _domain;
  final List<Technology> _items = [];
  int _page = 0;
  int _total = 0;
  bool _loading = false;
  String? _error;
  int _request = 0; // answers to an outdated request are dropped

  List<SearchHit>? _hits;
  String? _searchError;

  LearningRepository get _repo => ref.read(learningRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 300 && _items.length < _total && _error == null) _loadMore();
    });
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _request++;
    _loading = false;
    _page = 0;
    await _loadMore(replace: true);
  }

  Future<void> _loadMore({bool replace = false}) async {
    if (_loading) return;
    final request = _request;
    setState(() {
      _loading = true;
      _error = null;
      if (replace) _items.clear();
    });
    try {
      final (items, total) = await _repo.technologies(domainId: _domain, page: _page + 1);
      if (!mounted || request != _request) return;
      setState(() {
        _page++;
        _total = total;
        _items.addAll(items);
      });
    } on ApiException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.message);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    final q = text.trim();
    setState(() {
      _hits = null;
      _searchError = null;
    });
    if (q.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final hits = await _repo.search(q);
        if (mounted && _search.text.trim() == q) setState(() => _hits = hits);
      } on ApiException catch (e) {
        if (mounted && _search.text.trim() == q) setState(() => _searchError = e.message);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final domains = ref.watch(domainsProvider).valueOrNull ?? const <Domain>[];
    // Home already knows them; if it cannot load, the page is just the catalogue
    final mine = ref.watch(homeProvider).valueOrNull?.tracks ?? const <Enrollment>[];
    final searching = _search.text.trim().length >= 2;

    return Scaffold(
      appBar: AppBar(title: const Text('Learn')),
      body: PageList(
        controller: _scroll,
        onRefresh: () {
          ref
            ..invalidate(domainsProvider)
            ..invalidate(homeProvider);
          return _reload();
        },
        children: [
          TextField(
            controller: _search,
            onChanged: _onSearch,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search tracks, topics, lessons',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _onSearch('');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 12),
          if (searching) ..._results(context) else ..._catalogue(context, domains, mine),
        ],
      ),
    );
  }

  List<Widget> _results(BuildContext context) {
    if (_searchError != null) return [Messages(error: _searchError)];
    final hits = _hits;
    if (hits == null) return const [Center(child: CircularProgressIndicator())];
    if (hits.isEmpty) return const [Text('Nothing matches. Try another word.')];
    const icons = {'technology': Icons.map_outlined, 'topic': Icons.list_alt, 'lesson': Icons.menu_book_outlined};
    return [
      for (final h in hits)
        ListTile(
          leading: Icon(icons[h.kind]),
          title: Text(h.title),
          subtitle: Text(h.subtitle),
          onTap: () => context.push(h.kind == 'lesson' ? Routes.lesson(h.id) : Routes.track(h.slug)),
        ),
    ];
  }

  List<Widget> _catalogue(BuildContext context, List<Domain> domains, List<Enrollment> mine) {
    final slugs = {for (final t in mine) t.slug};
    final others = _items.where((t) => !slugs.contains(t.slug)).toList();
    return [
        if (mine.isNotEmpty) ...[
          for (final (i, t) in mine.indexed)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: _MyTrackCard(t, first: i == 0)),
          const SectionTitle('Explore'),
        ],
        if (domains.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (id, name) in [(null, 'All'), for (final d in domains) (d.id, d.name)])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(name),
                      selected: _domain == id,
                      onSelected: (_) {
                        _domain = id;
                        _reload();
                      },
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        _TechnologyGrid(others),
        if (_loading) const Center(child: CircularProgressIndicator()),
        if (_error != null) ...[
          Messages(error: _error),
          OutlinedButton(onPressed: _loadMore, child: const Text('Try again')),
        ],
        if (!_loading && _error == null && others.isEmpty)
          Text(_items.isEmpty ? 'No technologies here yet.' : 'You are already learning everything here.'),
        if (!_loading && _items.length < _total)
          TextButton(onPressed: _loadMore, child: const Text('Load more')),
      ];
  }
}

/// One of the learner's tracks; the first, the active one, stands out.
class _MyTrackCard extends StatelessWidget {
  const _MyTrackCard(this.track, {required this.first});

  final Enrollment track;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = first ? Colors.white : theme.colorScheme.onSurface;
    final soft = first ? onPlumSoft : theme.colorScheme.onSurfaceVariant;
    void open() => context.push(Routes.track(track.slug));
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (first) Text('Keep going', style: TextStyle(color: soft)),
        Row(children: [
          Expanded(
            child: Text(
              track.name,
              style: (first ? theme.textTheme.titleLarge : theme.textTheme.titleMedium)?.copyWith(color: color),
            ),
          ),
          Text('${track.progressPct}%', style: TextStyle(color: soft)),
        ]),
        Text(
          [
            if (track.currentTopic.isNotEmpty) track.currentTopic,
            '${track.lessonsDone} of ${track.lessonCount} lessons',
          ].join(' · '),
          style: TextStyle(color: soft),
        ),
        const SizedBox(height: 10),
        if (first)
          PlumProgress(track.progressPct / 100)
        else
          LinearProgressIndicator(
            value: track.progressPct / 100,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            backgroundColor: theme.colorScheme.outlineVariant,
          ),
      ],
    );
    if (first) return PlumCard(onTap: open, child: content);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: open, child: Padding(padding: const EdgeInsets.all(16), child: content)),
    );
  }
}

/// Technologies side by side; one per row when the learner uses large text.
class _TechnologyGrid extends StatelessWidget {
  const _TechnologyGrid(this.items);

  final List<Technology> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final columns = (box.maxWidth / (160 * scale)).floor().clamp(1, 3);
        return Column(
          children: [
            for (var i = 0; i < items.length; i += columns)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var c = 0; c < columns; c++) ...[
                        if (c > 0) const SizedBox(width: 12),
                        Expanded(child: i + c < items.length ? _card(context, items[i + c]) : const SizedBox()),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      });

  Widget _card(BuildContext context, Technology t) {
    final theme = Theme.of(context);
    final soft = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(Routes.track(t.slug)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.name, style: theme.textTheme.titleMedium),
              if (t.subtitle.isNotEmpty) Text(t.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: soft),
              const SizedBox(height: 4),
              Text(t.lessonCount == 0 ? 'Lessons coming soon' : '${t.lessonCount} lessons', style: soft),
            ],
          ),
        ),
      ),
    );
  }
}
