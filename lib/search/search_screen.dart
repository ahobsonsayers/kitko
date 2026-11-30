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

/// Searches places, GC codes and TB codes with one box.
///
/// The text decides what runs: a valid GC code adds a cache lookup, a valid TB
/// code adds a trackable lookup, and the place search always runs.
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

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _base = 'https://www.geocaching.com';

  final _controller = TextEditingController();
  late final _placeSearch = widget.placeSearch ?? PlaceSearch();

  List<Cache> _caches = const [];
  List<Trackable> _trackables = const [];
  List<Place> _places = const [];
  List<String> _notices = const [];
  bool _loading = false;
  bool _searched = false;

  /// The term the results describe, not what the field holds now: typing
  /// afterwards must not change a line about the last search.
  String _lastQuery = '';
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  String get _query => _controller.text.trim();

  String? get _hint {
    if (_query.isEmpty) return null;
    final upper = _query.toUpperCase();
    if (upper.startsWith('GC')) return 'GC code';
    if (upper.startsWith('TB')) return 'Trackable code';
    return 'Place';
  }

  Future<void> _submit() async {
    final query = _query;
    if (query.isEmpty) {
      setState(() {
        _clearResults();
        _searched = false;
      });
      return;
    }

    final seq = ++_seq;
    setState(() {
      _loading = true;
      _searched = true;
      _lastQuery = query;
      _clearResults();
    });

    await Future.wait([
      _lookupPlaces(query, seq),
      if (isGcCode(query)) _lookupCache(query, seq),
      if (isTrackableCode(query)) _lookupTrackable(query, seq),
    ]);

    if (!mounted || seq != _seq) return;
    setState(() => _loading = false);
  }

  Future<void> _lookupPlaces(String query, int seq) async {
    try {
      final places = await _placeSearch.search(query);
      if (!mounted || seq != _seq) return;
      setState(() => _places = places);
    } on PlaceSearchException catch (error) {
      _notice(error.message, seq);
    } on Object catch (error) {
      _notice(requestErrorMessage(error), seq);
    }
  }

  Future<void> _lookupCache(String query, int seq) async {
    try {
      final cache = await widget.client.lookupCode(query);
      if (!mounted || seq != _seq) return;
      setState(() => _caches = [cache]);
    } on SessionExpiredException {
      widget.onSessionExpired();
    } on CacheLookupException catch (error) {
      _notice(error.message, seq);
    } on Object catch (error) {
      _notice(requestErrorMessage(error), seq);
    }
  }

  Future<void> _lookupTrackable(String query, int seq) async {
    try {
      final trackable = await widget.client.lookupTrackable(query);
      if (!mounted || seq != _seq) return;
      setState(() => _trackables = [trackable]);
    } on SessionExpiredException {
      widget.onSessionExpired();
    } on TrackableLookupException catch (error) {
      _notice(error.message, seq);
    } on Object catch (error) {
      _notice(requestErrorMessage(error), seq);
    }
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

  void _clear() {
    _controller.clear();
    setState(() {
      _clearResults();
      _searched = false;
    });
  }

  void _clearResults() {
    _caches = const [];
    _trackables = const [];
    _places = const [];
    _notices = const [];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hint = _hint;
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
                hintText: 'Place, GC or TB code',
                helperText: hint,
                helperMaxLines: hint == null ? null : 2,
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
    if (!_searched) {
      return const _EmptySearch(
        icon: PhosphorIconsFill.magnifyingGlass,
        title: 'Search geocaching.com',
        lines: [
          'A place, a cache code (GC…) or a trackable code (TB…).',
          'Results open on the map.',
        ],
      );
    }

    final hasSections =
        _caches.isNotEmpty || _trackables.isNotEmpty || _places.isNotEmpty;
    if (!hasSections && _notices.isEmpty) {
      if (_loading) return const SizedBox.shrink();
      return _EmptySearch(
        icon: PhosphorIconsFill.magnifyingGlass,
        title: 'No results',
        lines: ['Nothing matched “$_lastQuery”. Try a place name or a code.'],
      );
    }

    return ListView(
      children: [
        for (final notice in _notices) _buildNotice(theme, notice),
        if (_caches.isNotEmpty) ...[
          _sectionHeader(theme, 'Caches'),
          for (final cache in _caches)
            CacheSummaryTile(
              key: ValueKey('search-${cache.geocode}'),
              cache: cache,
              distanceMeters: widget.mapReference.distanceTo(cache),
              showStatus: true,
              onTap: () => widget.onShowOnMap(cache),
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
      onTap: () => _openTrackable(trackable),
    );
  }

  Widget _buildPlace(Place place) {
    return ListTile(
      key: ValueKey('search-place-${place.lat},${place.lon}'),
      leading: const Icon(PhosphorIconsFill.mapPin),
      title: Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(place.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => widget.onShowPlace(place),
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
              Text(
                line,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
