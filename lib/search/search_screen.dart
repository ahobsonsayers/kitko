import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';
import 'package:string_search_algorithms/similarity.dart';

import '../api/cache.dart';
import '../api/error_message.dart';
import '../api/geocaching_client.dart';
import '../api/trackable.dart';
import '../map/map_reference.dart';
import '../widgets/cache_summary_tile.dart';
import '../widgets/error_retry_row.dart';
import '../widgets/external_link.dart';
import 'place_search.dart';
import 'search_history_store.dart';
import 'code_dialog.dart';
import 'coordinate_dialog.dart';

/// Searches places and cache names with one box.
///
/// A 600 ms pause runs both lookups in parallel from three characters. Enter
/// skips the pause and the length gates. Codes and coordinates have their own
/// cards and pop-ups below the search field.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.client,
    required this.mapReference,
    required this.onShowOnMap,
    required this.onShowPlace,
    required this.onShowCoordinate,
    required this.onSessionExpired,
    this.placeSearch,
    this.openUrl,
    this.historyStore,
  });

  final GeocachingClient client;
  final MapReference mapReference;
  final ValueChanged<Cache> onShowOnMap;
  final ValueChanged<Place> onShowPlace;
  final void Function({required double lat, required double lon})
  onShowCoordinate;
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
  static const _minPlaceLength = 3;
  static const _namePageSize = 50;
  static const _nameScanPageSize = 500;
  static const _namePageCap = 1000;
  static const _nameLocalCap = 5000;
  static const _localRadiusKm = 25;
  static const _kmPerLatDegree = 111.32;
  static const _resultsStep = 5;
  static const _placeFetchLimit = 20;
  static const _nameSimilarityCutoff = 0.6;
  static const _localNameNote =
      'Cache name search only covers caches within 25 km of the map centre';
  static final _wordSplit = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
  static final _similarity = StringSimilarityEngine(
    options: const SimilarityOptions(
      normalization: NormalizationOptions(
        toLowerCase: true,
        removeSpecialChars: true,
        removeAccents: true,
      ),
    ),
  );
  static const _teachingEmpty = _EmptySearch(
    icon: PhosphorIconsFill.magnifyingGlass,
    title: 'Search geocaching.com',
    lines: ['Try “Bristol” or “Church Micro”.'],
  );

  final _controller = TextEditingController();
  final _scroll = ScrollController();
  late final _placeSearch = widget.placeSearch ?? PlaceSearch();
  late final _historyStore =
      widget.historyStore ?? SharedPreferencesSearchHistoryStore();

  List<Cache> _caches = const [];
  List<Place> _places = const [];
  List<String> _notices = const [];
  List<String> _history = const [];
  bool _historyTouched = false;
  bool _historyCleared = false;
  bool _loading = false;
  bool _nameLoading = false;
  bool _searched = false;
  bool _codeLoading = false;
  String? _codeError;
  String? _lastCode;
  Trackable? _codeTrackable;
  ({double lat, double lon})? _nameOrigin;
  bool _nameLocal = false;
  ({double lat, double lon})? _localAreaOrigin;
  List<Cache>? _localAreaCaches;
  int _nameSkip = 0;
  int _nameTotal = 0;
  bool _nameExhausted = true;
  bool _loadingMoreNames = false;
  String? _namePageError;
  int _visibleCaches = _resultsStep;
  int _visiblePlaces = _resultsStep;

  /// The account tier names the Premium mark on a row; null until it lands.
  bool? _isPremium;
  late final Future<bool> _premium;

  /// The term the results describe, not what the field holds now: typing
  /// afterwards must not change a line about the last search.
  String _lastQuery = '';
  int _seq = 0;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _premium = _loadProfile();
    unawaited(_loadHistory());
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
  Future<bool> _loadProfile() async {
    try {
      final profile = await widget.client.profile();
      if (mounted) setState(() => _isPremium = profile.isPremium);
      return profile.isPremium;
    } on Object {
      // The row falls back to the crown; the search itself reports failures.
      return false;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _scroll.dispose();
    if (widget.placeSearch == null) _placeSearch.close();
    super.dispose();
  }

  void _onTextChanged() {
    _debounce?.cancel();
    if (_query.isEmpty) {
      _reset();
      return;
    }
    setState(() {
      _seq++;
      _codeLoading = false;
      _codeError = null;
      _codeTrackable = null;
      _lastCode = null;
    });
    _debounce = Timer(_debounceDelay, () => _search(live: true));
  }

  String get _query => _controller.text.trim();

  void _submit() {
    _debounce?.cancel();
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

    if (_scroll.hasClients) _scroll.jumpTo(0);
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _searched = true;
      _lastQuery = query;
      _notices = const [];
      _codeLoading = false;
      _codeError = null;
      _codeTrackable = null;
      _lastCode = null;
      _resetNamePaging();
      _nameLoading = true;
      _visiblePlaces = _resultsStep;
    });

    await Future.wait([
      _lookupPlaces(query, seq),
      _lookupNameCaches(query, seq),
    ]);

    if (!mounted || seq != _seq) return;
    setState(() => _loading = false);
  }

  void _reset() {
    _debounce?.cancel();
    _seq++;
    setState(() {
      _clearResults();
      _searched = false;
      _loading = false;
    });
  }

  Future<void> _lookupPlaces(String query, int seq) async {
    try {
      final places = await _placeSearch.search(query, limit: _placeFetchLimit);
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

  void _resetNamePaging() {
    _nameOrigin = null;
    _nameLocal = false;
    _nameLoading = false;
    _nameSkip = 0;
    _nameTotal = 0;
    _nameExhausted = true;
    _loadingMoreNames = false;
    _namePageError = null;
    _visibleCaches = _resultsStep;
  }

  List<String> _words(String value) => value
      .toLowerCase()
      .split(_wordSplit)
      .where((word) => word.isNotEmpty)
      .toList(growable: false);

  double _nameSimilarity(String query, List<String> queryWords, String name) {
    final whole = _similarity.compare(
      query,
      name,
      algorithm: SimilarityAlgorithm.composite,
    );
    final nameWords = _words(name);
    if (queryWords.isEmpty || nameWords.isEmpty) return whole;
    var total = 0.0;
    for (final queryWord in queryWords) {
      var best = 0.0;
      for (final nameWord in nameWords) {
        final score = _similarity.compare(
          queryWord,
          nameWord,
          algorithm: SimilarityAlgorithm.composite,
        );
        if (score > best) best = score;
      }
      total += best;
    }
    return max(whole, total / queryWords.length);
  }

  List<Cache> _rankByName(
    String query,
    List<Cache> rows, {
    bool filter = false,
  }) {
    final queryWords = _words(query);
    final scored = <({Cache cache, double score, int order})>[];
    for (final cache in rows) {
      final score = _nameSimilarity(query, queryWords, cache.name);
      if (filter && score < _nameSimilarityCutoff) continue;
      scored.add((cache: cache, score: score, order: scored.length));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.order.compareTo(b.order);
    });
    return [for (final row in scored) row.cache];
  }

  bool _namePageDone(SearchPage page, int skip, int total, int cap) =>
      page.caches.isEmpty || skip >= total.clamp(0, cap).toInt();

  SearchBox _localBox(({double lat, double lon}) origin) {
    final latDelta = _localRadiusKm / _kmPerLatDegree;
    final lonDelta = latDelta / cos(origin.lat * pi / 180);
    return SearchBox(
      maxLat: min(90, origin.lat + latDelta),
      minLon: origin.lon - lonDelta,
      minLat: max(-90, origin.lat - latDelta),
      maxLon: origin.lon + lonDelta,
    );
  }

  Future<SearchPage> _fetchNamePage({
    required String query,
    required ({double lat, double lon}) origin,
    required bool premium,
    required int skip,
  }) {
    if (premium) {
      return widget.client.searchByName(
        query: query,
        lat: origin.lat,
        lon: origin.lon,
        take: _namePageSize,
        skip: skip,
      );
    }
    return widget.client.searchViewport(
      lat: origin.lat,
      lon: origin.lon,
      box: _localBox(origin),
      take: _nameScanPageSize,
      skip: skip,
    );
  }

  Future<void> _lookupNameCaches(String query, int seq) async {
    final origin = widget.mapReference.centre;
    if (origin == null) {
      if (!mounted || seq != _seq) return;
      setState(() => _nameLoading = false);
      _notice('Open the map first to search cache names', seq);
      return;
    }
    final premium = await _premium;
    if (!mounted || seq != _seq) return;
    _nameOrigin = origin;
    if (!premium) setState(() => _nameLocal = true);
    try {
      List<Cache> matched;
      var skip = 0;
      var total = 0;
      var exhausted = false;
      if (premium) {
        final seen = <String>{};
        final loaded = <Cache>[];
        while (loaded.length < _resultsStep &&
            !exhausted &&
            skip < _namePageCap) {
          final page = await _fetchNamePage(
            query: query,
            origin: origin,
            premium: true,
            skip: skip,
          );
          if (!mounted || seq != _seq) return;
          for (final cache in page.caches) {
            if (seen.add(cache.geocode)) loaded.add(cache);
          }
          skip += page.caches.length;
          total = page.total;
          exhausted = _namePageDone(page, skip, total, _namePageCap);
        }
        matched = _rankByName(query, loaded);
      } else {
        var rows = _localAreaCaches;
        if (_localAreaOrigin != origin || rows == null) {
          final scanned = <Cache>[];
          final seen = <String>{};
          void addPage(SearchPage page) {
            for (final cache in page.caches) {
              if (!seen.add(cache.geocode)) continue;
              scanned.add(cache);
            }
          }

          final first = await _fetchNamePage(
            query: query,
            origin: origin,
            premium: false,
            skip: 0,
          );
          if (!mounted || seq != _seq) return;
          addPage(first);
          skip = first.caches.length;
          total = first.total;
          exhausted = _namePageDone(first, skip, total, _nameLocalCap);
          if (!exhausted) {
            final limit = total.clamp(0, _nameLocalCap).toInt();
            final remaining = <int>[
              for (var s = skip; s < limit; s += _nameScanPageSize) s,
            ];
            final pages = await Future.wait([
              for (final pageSkip in remaining)
                _fetchNamePage(
                  query: query,
                  origin: origin,
                  premium: false,
                  skip: pageSkip,
                ),
            ], eagerError: true);
            if (!mounted || seq != _seq) return;
            for (final page in pages) {
              addPage(page);
              skip += page.caches.length;
              total = page.total;
            }
          }
          _localAreaOrigin = origin;
          _localAreaCaches = scanned;
          rows = scanned;
        }
        matched = _rankByName(query, rows, filter: true);
        exhausted = true;
      }
      setState(() {
        _nameLocal = !premium;
        _nameLoading = false;
        _caches = matched;
        _nameSkip = skip;
        _nameTotal = total;
        _nameExhausted = exhausted;
        _visibleCaches = _resultsStep;
      });
    } on SessionExpiredException {
      if (!mounted || seq != _seq) return;
      setState(() => _nameLoading = false);
      widget.onSessionExpired();
    } on Object catch (error) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _caches = const [];
        _nameLoading = false;
      });
      _notice(requestErrorMessage(error), seq);
    }
  }

  Future<void> _loadMoreCaches({bool retry = false}) async {
    if (_query != _lastQuery) return;
    if (_namePageError != null && !retry) return;
    if (_visibleCaches < _caches.length) {
      setState(() {
        _visibleCaches = min(_visibleCaches + _resultsStep, _caches.length);
      });
      return;
    }
    if (_nameExhausted || _loadingMoreNames) return;
    final origin = _nameOrigin;
    if (origin == null) return;
    final seq = _seq;
    final query = _lastQuery;
    final premium = !_nameLocal;
    setState(() {
      _loadingMoreNames = true;
      _namePageError = null;
    });
    try {
      while (_caches.length < _visibleCaches + _resultsStep &&
          !_nameExhausted &&
          _nameSkip < _namePageCap) {
        final page = await _fetchNamePage(
          query: query,
          origin: origin,
          premium: premium,
          skip: _nameSkip,
        );
        if (!mounted || seq != _seq) return;
        setState(() {
          final seen = {for (final cache in _caches) cache.geocode};
          final added = [
            for (final cache in page.caches)
              if (seen.add(cache.geocode)) cache,
          ];
          _caches = _rankByName(query, [..._caches, ...added]);
          _nameSkip += page.caches.length;
          _nameTotal = page.total;
          _nameExhausted = _namePageDone(
            page,
            _nameSkip,
            _nameTotal,
            _namePageCap,
          );
        });
      }
      if (!mounted || seq != _seq) return;
      setState(() {
        _visibleCaches = min(_visibleCaches + _resultsStep, _caches.length);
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

  void _showMorePlaces() {
    setState(() {
      _visiblePlaces = min(_visiblePlaces + _resultsStep, _places.length);
    });
  }

  Future<void> _openCodeDialog() async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const CodeDialog(),
    );
    if (!mounted || code == null) return;
    unawaited(_lookupCode(code));
  }

  Future<void> _openCoordinateDialog() async {
    final point = await showDialog<({double lat, double lon})>(
      context: context,
      builder: (_) =>
          CoordinateDialog(initialCentre: widget.mapReference.centre),
    );
    if (!mounted || point == null) return;
    widget.onShowCoordinate(lat: point.lat, lon: point.lon);
  }

  Future<void> _lookupCode(String code) async {
    final normalized = code.trim().toUpperCase();
    final seq = ++_seq;
    _debounce?.cancel();
    setState(() {
      _clearResults();
      _searched = false;
      _loading = false;
      _nameLoading = false;
      _codeLoading = true;
      _lastCode = normalized;
      _lastQuery = normalized;
    });
    if (isGcCode(normalized)) {
      try {
        final cache = await widget.client.lookupCode(normalized);
        if (!mounted || seq != _seq) return;
        setState(() => _codeLoading = false);
        widget.onShowOnMap(cache);
      } on SessionExpiredException {
        if (!mounted || seq != _seq) return;
        setState(() => _codeLoading = false);
        widget.onSessionExpired();
      } on CacheLookupException catch (error) {
        _codeFailure(error.message, seq);
      } on Object catch (error) {
        _codeFailure(requestErrorMessage(error), seq);
      }
      return;
    }
    try {
      final trackable = await widget.client.lookupTrackable(normalized);
      if (!mounted || seq != _seq) return;
      setState(() {
        _codeLoading = false;
        _codeTrackable = trackable;
      });
    } on SessionExpiredException {
      if (!mounted || seq != _seq) return;
      setState(() => _codeLoading = false);
      widget.onSessionExpired();
    } on TrackableLookupException catch (error) {
      _codeFailure(error.message, seq);
    } on Object catch (error) {
      _codeFailure(requestErrorMessage(error), seq);
    }
  }

  void _codeFailure(String message, int seq) {
    if (!mounted || seq != _seq) return;
    setState(() {
      _codeLoading = false;
      _codeError = message;
    });
  }

  void _notice(String message, int seq) {
    if (!mounted || seq != _seq) return;
    setState(() => _notices = [..._notices, message]);
  }

  Future<void> _openTrackable(Trackable trackable) {
    final uri = Uri.parse('$_base/track/details.aspx')
        .replace(queryParameters: {'tracker': trackable.code});
    return openExternalUrl(
      context,
      uri,
      open: widget.openUrl,
      failure: 'Could not open geocaching.com',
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
    _places = const [];
    _notices = const [];
    _codeLoading = false;
    _codeError = null;
    _codeTrackable = null;
    _lastCode = null;
    _resetNamePaging();
    _visiblePlaces = _resultsStep;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                hintText: 'Cache name or place',
                prefixIcon: const Icon(Icons.search),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 6),
                  child: Text(
                    'Search directly by',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _SearchShortcut(
                        key: const ValueKey('search-code-shortcut'),
                        icon: PhosphorIconsFill.tag,
                        label: 'Geocache / Trackable code',
                        onTap: _openCodeDialog,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SearchShortcut(
                        key: const ValueKey('search-coordinate-shortcut'),
                        icon: PhosphorIconsFill.mapPin,
                        label: 'Coordinates',
                        onTap: _openCoordinateDialog,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody(theme)),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_codeLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_codeError case final error?) {
      return ListView(
        children: [
          ErrorRetryRow(
            message: error,
            onRetry: () {
              final code = _lastCode;
              if (code != null) unawaited(_lookupCode(code));
            },
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          ),
        ],
      );
    }
    if (_codeTrackable case final trackable?) {
      return ListView(
        children: [
          _sectionHeader(theme, 'Trackables'),
          _buildTrackable(theme, trackable),
        ],
      );
    }
    if (_query.isEmpty) {
      if (_history.isEmpty) return _teachingEmpty;
      return ListView(children: _recentItems(theme, _history));
    }

    final suggestions = suggestSearchTerms(_history, _query);
    final showCaches = _caches.isNotEmpty || _nameLoading;
    final hasSections = showCaches || _places.isNotEmpty;
    final hasResults =
        suggestions.isNotEmpty || _notices.isNotEmpty || hasSections;
    if (!hasResults) {
      if (!_searched) return _teachingEmpty;
      if (_loading) return const SizedBox.shrink();
      return _EmptySearch(
        icon: PhosphorIconsFill.magnifyingGlass,
        title: 'No results',
        lines: [
          'Nothing matched “$_lastQuery”. Try a place or cache name.',
          if (_nameLocal) _localNameNote,
        ],
      );
    }

    return ListView(
      controller: _scroll,
      children: [
        if (suggestions.isNotEmpty) ..._recentItems(theme, suggestions),
        for (final notice in _notices)
          ErrorRetryRow(
            message: notice,
            onRetry: _submit,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          ),
        if (showCaches) ...[
          _sectionHeader(theme, 'Caches'),
          if (_nameLocal) _buildLocalNote(theme),
          for (final cache in _caches.take(_visibleCaches))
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
          if (_nameLoading)
            const Padding(
              key: ValueKey('search-caches-loading'),
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_loadingMoreNames)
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
                    onPressed: () => unawaited(_loadMoreCaches(retry: true)),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          else if (_visibleCaches < _caches.length || !_nameExhausted)
            _loadMoreButton(
              key: const ValueKey('search-caches-more'),
              onPressed: () => unawaited(_loadMoreCaches()),
            ),
        ],
        if (_places.isNotEmpty) ...[
          _sectionHeader(theme, 'Places'),
          for (final place in _places.take(_visiblePlaces)) _buildPlace(place),
          if (_places.length > _visiblePlaces)
            _loadMoreButton(
              key: const ValueKey('search-places-more'),
              onPressed: _showMorePlaces,
            ),
        ],
      ],
    );
  }

  Widget _buildLocalNote(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Text(
        _localNameNote,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _loadMoreButton({required Key key, required VoidCallback onPressed}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: key,
          onPressed: onPressed,
          child: const Text('Load more'),
        ),
      ),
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

/// A pressable shortcut card under the search field.
class _SearchShortcut extends StatelessWidget {
  const _SearchShortcut({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The search screen's empty state: what to search for, and where it goes.
class _EmptySearch extends StatelessWidget {
  const _EmptySearch({
    required this.icon,
    required this.title,
    required this.lines,
  });

  final IconData icon;
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lineStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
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
          ],
        ),
      ),
    );
  }
}
