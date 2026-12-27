import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/cache.dart';
import '../api/error_message.dart';
import '../api/geocaching_client.dart';
import '../api/trackable.dart';
import '../map/map_reference.dart';
import '../widgets/cache_summary_tile.dart';
import 'place_search.dart';
import 'search_history_store.dart';

/// Searches cache names, places, GC codes and TB codes with one box.
///
/// A 600 ms pause runs the lookups in parallel: places from three characters,
/// cache names for plain text from three characters, and a code lookup once
/// the code is plausibly complete. Enter skips the pause and the length gates.
/// A live code failure reports after 1.5 s of quiet; on Enter it reports at
/// once.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.client,
    required this.mapReference,
    required this.onShowOnMap,
    required this.onShowPlace,
    required this.onSessionExpired,
    this.placeSearch,
    this.openUrl,
    this.historyStore,
  });

  final GeocachingClient client;
  final MapReference mapReference;
  final ValueChanged<Cache> onShowOnMap;
  final ValueChanged<Place> onShowPlace;
  final VoidCallback onSessionExpired;

  /// Injected by tests; the screen owns a [PlaceSearch] otherwise.
  final PlaceSearch? placeSearch;

  /// Injected by tests; opens geocaching.com in the browser otherwise.
  final Future<bool> Function(Uri)? openUrl;

  /// Injected by tests; the screen owns a [SearchHistoryStore] otherwise.
  final SearchHistoryStore? historyStore;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _base = 'https://www.geocaching.com';
  static const _debounceDelay = Duration(milliseconds: 600);
  static const _codeNoticeDelay = Duration(milliseconds: 1500);
  static const _minPlaceLength = 3;
  static const _minLiveGcLength = 6;
  static const _minLiveTbLength = 7;
  static const _namePageSize = 50;
  static const _namePageCap = 1000;
  static const _teachingEmpty = _EmptySearch(
    icon: PhosphorIconsFill.magnifyingGlass,
    title: 'Search geocaching.com',
    lines: ['A cache name, a place,', 'a GC code or a TB code.'],
    footnote: 'Results open on the map.',
  );

  final _controller = TextEditingController();
  final _scroll = ScrollController();
  late final _placeSearch = widget.placeSearch ?? PlaceSearch();
  late final _historyStore =
      widget.historyStore ?? SharedPreferencesSearchHistoryStore();

  List<Cache> _caches = const [];
  List<Trackable> _trackables = const [];
  List<Place> _places = const [];
  List<String> _notices = const [];
  List<String> _history = const [];
  bool _historyTouched = false;
  bool _historyCleared = false;
  bool _loading = false;
  bool _codeNoticePending = false;
  bool _searched = false;
  ({double lat, double lon})? _nameOrigin;
  int _nameSkip = 0;
  int _nameTotal = 0;
  bool _nameExhausted = true;
  bool _loadingMoreNames = false;
  String? _namePageError;

  /// The account tier names the Premium mark on a row; null until it lands.
  bool? _isPremium;

  /// The term the results describe, not what the field holds now: typing
  /// afterwards must not change a line about the last search.
  String _lastQuery = '';
  int _seq = 0;
  Timer? _debounce;
  Timer? _codeNoticeTimer;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _scroll.addListener(_onScroll);
    unawaited(_loadHistory());
    unawaited(_loadProfile());
  }

  Future<void> _loadHistory() async {
    final List<String> loaded;
    try {
      loaded = await _historyStore.read();
    } on Object {
      return;
    }
    if (!mounted || _historyCleared) return;
    if (!_historyTouched) {
      setState(() => _history = loaded);
      return;
    }
    final merged = [..._history];
    for (final term in loaded) {
      if (merged.length >= maxSearchHistory) break;
      final lower = term.toLowerCase();
      if (merged.any((existing) => existing.toLowerCase() == lower)) continue;
      merged.add(term);
    }
    if (merged.length != _history.length) {
      setState(() => _history = merged);
      unawaited(_historyStore.save(merged));
    }
  }

  void _remember(String raw) {
    final term = raw.trim();
    if (term.isEmpty) return;
    final terms = rememberSearchTerm(_history, term);
    if (listEquals(terms, _history)) return;
    _historyTouched = true;
    setState(() => _history = terms);
    unawaited(_historyStore.save(terms));
  }

  /// Names the Premium mark on a row. A failed read leaves it unknown and
  /// must not delay the search.
  Future<void> _loadProfile() async {
    try {
      final profile = await widget.client.profile();
      if (mounted) setState(() => _isPremium = profile.isPremium);
    } on Object {
      // The row falls back to the crown; the search itself reports failures.
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _codeNoticeTimer?.cancel();
    _controller.removeListener(_onTextChanged);
    _scroll.removeListener(_onScroll);
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    _debounce?.cancel();
    _cancelCodeNotice();
    if (_query.isEmpty) {
      _reset();
      return;
    }
    setState(() => _seq++);
    _debounce = Timer(_debounceDelay, () => _search(live: true));
  }

  void _cancelCodeNotice() {
    _codeNoticeTimer?.cancel();
    _codeNoticePending = false;
  }

  String get _query => _controller.text.trim();

  String? get _hint {
    if (_query.isEmpty) return null;
    final upper = _query.toUpperCase();
    if (upper.startsWith('GC')) return 'GC code';
    if (upper.startsWith('TB')) return 'Trackable code';
    return 'Cache names and places';
  }

  String? get _helper {
    if (_query.isNotEmpty) return _hint;
    if (_history.isNotEmpty) {
      return 'Search a cache name, place, GC or TB code. Results open on the map.';
    }
    return null;
  }

  void _submit() {
    _debounce?.cancel();
    _cancelCodeNotice();
    _remember(_query);
    _search(live: false);
  }

  Future<void> _search({required bool live}) async {
    final query = _query;
    if (query.isEmpty) {
      _reset();
      return;
    }
    if (live && query.length < _minPlaceLength) {
      setState(() {
        _loading = false;
        _resetNamePaging();
      });
      return;
    }

    final isGc = isGcCode(query);
    final isTb = isTrackableCode(query);
    final lookupCache = isGc && (!live || query.length >= _minLiveGcLength);
    final lookupTrackable = isTb && (!live || query.length >= _minLiveTbLength);
    final nameQuery = !isGc && !isTb;

    if (_scroll.hasClients) _scroll.jumpTo(0);
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _searched = true;
      _lastQuery = query;
      _notices = const [];
      _resetNamePaging();
      if (!lookupCache) _caches = const [];
      if (!lookupTrackable) _trackables = const [];
    });

    await Future.wait([
      _lookupPlaces(query, seq),
      if (nameQuery) _lookupNameCaches(query, seq),
      if (lookupCache) _lookupCache(query, seq, live: live),
      if (lookupTrackable) _lookupTrackable(query, seq, live: live),
    ]);

    if (!mounted || seq != _seq) return;
    setState(() => _loading = false);
  }

  void _reset() {
    _debounce?.cancel();
    _cancelCodeNotice();
    _seq++;
    setState(() {
      _clearResults();
      _searched = false;
      _loading = false;
    });
  }

  Future<void> _lookupPlaces(String query, int seq) async {
    try {
      final places = await _placeSearch.search(query);
      if (!mounted || seq != _seq) return;
      setState(() => _places = places);
    } on PlaceSearchException catch (error) {
      if (!mounted || seq != _seq) return;
      setState(() => _places = const []);
      _notice(error.message, seq);
    } on Object catch (error) {
      if (!mounted || seq != _seq) return;
      setState(() => _places = const []);
      _notice(requestErrorMessage(error), seq);
    }
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 400) {
      unawaited(_loadMoreNameCaches());
    }
  }

  void _resetNamePaging() {
    _nameOrigin = null;
    _nameSkip = 0;
    _nameTotal = 0;
    _nameExhausted = true;
    _loadingMoreNames = false;
    _namePageError = null;
  }

  bool _namePageDone(SearchPage page) =>
      page.caches.isEmpty ||
      _nameSkip >= _nameTotal.clamp(0, _namePageCap).toInt();

  Future<void> _lookupNameCaches(String query, int seq) async {
    final origin = widget.mapReference.centre;
    if (origin == null) {
      _notice('Open the map first to search cache names', seq);
      return;
    }
    _nameOrigin = origin;
    try {
      final page = await widget.client.searchByName(
        query: query,
        lat: origin.lat,
        lon: origin.lon,
        take: _namePageSize,
      );
      if (!mounted || seq != _seq) return;
      setState(() {
        _caches = page.caches;
        _nameSkip = page.caches.length;
        _nameTotal = page.total;
        _nameExhausted = _namePageDone(page);
      });
    } on SessionExpiredException {
      widget.onSessionExpired();
    } on Object catch (error) {
      if (!mounted || seq != _seq) return;
      setState(() => _caches = const []);
      _notice(requestErrorMessage(error), seq);
    }
  }

  Future<void> _loadMoreNameCaches({bool retry = false}) async {
    if (_nameExhausted || _loadingMoreNames) return;
    if (_namePageError != null && !retry) return;
    if (_query != _lastQuery) return;
    final origin = _nameOrigin;
    if (origin == null) return;
    final seq = _seq;
    final skip = _nameSkip;
    final query = _lastQuery;
    setState(() {
      _loadingMoreNames = true;
      _namePageError = null;
    });
    try {
      final page = await widget.client.searchByName(
        query: query,
        lat: origin.lat,
        lon: origin.lon,
        take: _namePageSize,
        skip: skip,
      );
      if (!mounted || seq != _seq) return;
      setState(() {
        final seen = {for (final cache in _caches) cache.geocode};
        final added = [
          for (final cache in page.caches)
            if (seen.add(cache.geocode)) cache,
        ];
        _caches = [..._caches, ...added];
        _nameSkip += page.caches.length;
        _nameTotal = page.total;
        _nameExhausted = _namePageDone(page);
        _loadingMoreNames = false;
      });
    } on SessionExpiredException {
      if (!mounted || seq != _seq) return;
      setState(() => _loadingMoreNames = false);
      widget.onSessionExpired();
    } on Object catch (error) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loadingMoreNames = false;
        _namePageError = requestErrorMessage(error);
      });
    }
  }

  Future<void> _lookupCache(String query, int seq, {required bool live}) async {
    try {
      final cache = await widget.client.lookupCode(query);
      if (!mounted || seq != _seq) return;
      setState(() => _caches = [cache]);
    } on SessionExpiredException {
      widget.onSessionExpired();
    } on CacheLookupException catch (error) {
      _cacheFailure(error.message, seq, live: live);
    } on Object catch (error) {
      _cacheFailure(requestErrorMessage(error), seq, live: live);
    }
  }

  Future<void> _lookupTrackable(
    String query,
    int seq, {
    required bool live,
  }) async {
    try {
      final trackable = await widget.client.lookupTrackable(query);
      if (!mounted || seq != _seq) return;
      setState(() => _trackables = [trackable]);
    } on SessionExpiredException {
      widget.onSessionExpired();
    } on TrackableLookupException catch (error) {
      _trackableFailure(error.message, seq, live: live);
    } on Object catch (error) {
      _trackableFailure(requestErrorMessage(error), seq, live: live);
    }
  }

  void _cacheFailure(String message, int seq, {required bool live}) {
    if (!mounted || seq != _seq) return;
    setState(() => _caches = const []);
    _codeNotice(message, seq, live: live);
  }

  void _trackableFailure(String message, int seq, {required bool live}) {
    if (!mounted || seq != _seq) return;
    setState(() => _trackables = const []);
    _codeNotice(message, seq, live: live);
  }

  void _codeNotice(String message, int seq, {required bool live}) {
    if (!live) {
      _notice(message, seq);
      return;
    }
    _codeNoticeTimer?.cancel();
    _codeNoticePending = true;
    _codeNoticeTimer = Timer(_codeNoticeDelay, () {
      if (!mounted || seq != _seq) return;
      setState(() {
        _codeNoticePending = false;
        _notices = [..._notices, message];
      });
    });
  }

  void _notice(String message, int seq) {
    if (!mounted || seq != _seq) return;
    setState(() => _notices = [..._notices, message]);
  }

  Future<void> _openTrackable(Trackable trackable) async {
    final uri = Uri.parse('$_base/track/details.aspx')
        .replace(queryParameters: {'tracker': trackable.code});
    final open =
        widget.openUrl ??
        (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    bool opened;
    try {
      opened = await open(uri);
    } on Exception {
      opened = false;
    }
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open geocaching.com')),
    );
  }

  void _clear() => _controller.clear();

  void _rerun(String term) {
    _controller.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    _submit();
  }

  void _clearHistory() {
    _historyCleared = true;
    _historyTouched = true;
    setState(() => _history = const []);
    unawaited(_historyStore.clear());
  }

  void _clearResults() {
    _caches = const [];
    _trackables = const [];
    _places = const [];
    _notices = const [];
    _resetNamePaging();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final helper = _helper;
    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'Cache name, place or code',
                helperText: helper,
                helperMaxLines: helper == null ? null : 2,
                prefixIcon: Icon(
                  isGcCode(_query)
                      ? Icons.tag
                      : isTrackableCode(_query)
                      ? Icons.travel_explore
                      : Icons.search,
                ),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: _clear,
                        icon: const Icon(Icons.clear),
                      ),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(child: _buildBody(theme)),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_query.isEmpty) {
      if (_history.isEmpty) return _teachingEmpty;
      return ListView(children: _recentItems(theme, _history));
    }

    final suggestions = suggestSearchTerms(_history, _query);
    final hasSections =
        _caches.isNotEmpty || _trackables.isNotEmpty || _places.isNotEmpty;
    final hasResults =
        suggestions.isNotEmpty || _notices.isNotEmpty || hasSections;
    if (!hasResults) {
      if (!_searched) return _teachingEmpty;
      if (_loading || _codeNoticePending) return const SizedBox.shrink();
      return _EmptySearch(
        icon: PhosphorIconsFill.magnifyingGlass,
        title: 'No results',
        lines: [
          'Nothing matched “$_lastQuery”. Try a cache name, place or code.',
        ],
      );
    }

    return ListView(
      controller: _scroll,
      children: [
        if (suggestions.isNotEmpty) ..._recentItems(theme, suggestions),
        for (final notice in _notices) _buildNotice(theme, notice),
        if (_caches.isNotEmpty) ...[
          _sectionHeader(theme, 'Caches'),
          for (final cache in _caches)
            CacheSummaryTile(
              key: ValueKey('search-${cache.geocode}'),
              cache: cache,
              distanceMeters: widget.mapReference.distanceTo(cache),
              showStatus: true,
              isPremium: _isPremium,
              onTap: () {
                _remember(_lastQuery);
                widget.onShowOnMap(cache);
              },
            ),
          if (_loadingMoreNames)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_namePageError case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(child: Text(error)),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () =>
                        unawaited(_loadMoreNameCaches(retry: true)),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
        ],
        if (_trackables.isNotEmpty) ...[
          _sectionHeader(theme, 'Trackables'),
          for (final trackable in _trackables)
            _buildTrackable(theme, trackable),
        ],
        if (_places.isNotEmpty) ...[
          _sectionHeader(theme, 'Places'),
          for (final place in _places) _buildPlace(place),
        ],
      ],
    );
  }

  List<Widget> _recentItems(ThemeData theme, List<String> terms) {
    final style = theme.textTheme.titleSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Row(
          children: [
            Expanded(child: Text('Recent searches', style: style)),
            TextButton(onPressed: _clearHistory, child: const Text('Clear')),
          ],
        ),
      ),
      for (final term in terms)
        ListTile(
          key: ValueKey('search-recent-$term'),
          leading: const Icon(PhosphorIconsFill.clockCounterClockwise),
          title: Text(term, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => _rerun(term),
        ),
    ];
  }

  Widget _buildNotice(ThemeData theme, String notice) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              notice,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(onPressed: _submit, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _sectionHeader(ThemeData theme, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildTrackable(ThemeData theme, Trackable trackable) {
    final facts = [
      trackable.typeName,
      trackable.code,
      trackable.owner,
      trackable.lastSeen,
    ].whereType<String>().join(' · ');
    return ListTile(
      key: ValueKey('search-trackable-${trackable.code}'),
      leading: const Icon(PhosphorIconsFill.tag),
      title: Text(trackable.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(facts, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.open_in_new),
      onTap: () {
        _remember(_lastQuery);
        _openTrackable(trackable);
      },
    );
  }

  Widget _buildPlace(Place place) {
    return ListTile(
      key: ValueKey('search-place-${place.lat},${place.lon}'),
      leading: const Icon(PhosphorIconsFill.mapPin),
      title: Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(place.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () {
        _remember(_lastQuery);
        widget.onShowPlace(place);
      },
    );
  }
}

/// The search screen's empty state: what to search for, and where it goes.
class _EmptySearch extends StatelessWidget {
  const _EmptySearch({
    required this.icon,
    required this.title,
    required this.lines,
    this.footnote,
  });

  final IconData icon;
  final String title;
  final List<String> lines;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lineStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(
              title,
              style: theme.textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            for (final line in lines)
              Text(line, textAlign: TextAlign.center, style: lineStyle),
            if (footnote case final note?) ...[
              const SizedBox(height: 8),
              Text(note, textAlign: TextAlign.center, style: lineStyle),
            ],
          ],
        ),
      ),
    );
  }
}
