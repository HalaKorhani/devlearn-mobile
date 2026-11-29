import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/async_view.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../learning/data/learning_repository.dart';
import '../../learning/domain/models.dart';

/// The catalogue: search, filter by domain, and pages that load as you scroll.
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
    final searching = _search.text.trim().length >= 2;

    return Scaffold(
      appBar: AppBar(title: const Text('Tracks')),
      body: PageList(
        controller: _scroll,
        onRefresh: () {
          ref.invalidate(domainsProvider);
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
          if (searching) ..._results(context) else ..._catalogue(context, domains),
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

  List<Widget> _catalogue(BuildContext context, List<Domain> domains) => [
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
        for (final t in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                title: Text(t.name),
                subtitle: Text([
                  if (t.subtitle.isNotEmpty) t.subtitle,
                  t.lessonCount == 0 ? 'Lessons coming soon' : '${t.lessonCount} lessons',
                ].join('\n')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(Routes.track(t.slug)),
              ),
            ),
          ),
        if (_loading) const Center(child: CircularProgressIndicator()),
        if (_error != null) ...[
          Messages(error: _error),
          OutlinedButton(onPressed: _loadMore, child: const Text('Try again')),
        ],
        if (!_loading && _error == null && _items.isEmpty) const Text('No technologies here yet.'),
        if (!_loading && _items.length < _total)
          TextButton(onPressed: _loadMore, child: const Text('Load more')),
      ];
}
