import 'package:flutter/material.dart';

import '../api/cache.dart';
import '../api/error_message.dart';
import '../api/geocaching_client.dart';
import '../map/map_reference.dart';
import '../widgets/cache_summary_tile.dart';
import '../widgets/error_card.dart';

/// One of the user's lists, each a paged search of their own logs.
class PagedCacheList extends StatefulWidget {
  const PagedCacheList({
    super.key,
    required this.fetch,
    required this.emptyText,
    required this.mapReference,
    required this.onShowOnMap,
    required this.onSessionExpired,
    this.loadingText,
    this.isPremium,
    this.dateFormat,
  });

  /// Fetches the page starting at [skip].
  final Future<SearchPage> Function(int skip) fetch;
  final String emptyText;
  final MapReference mapReference;
  final ValueChanged<Cache> onShowOnMap;
  final VoidCallback onSessionExpired;

  /// A line under the first-load spinner, for work that is visibly slow.
  final String? loadingText;

  /// Whether the account is Premium, for the Premium-only row label.
  final bool? isPremium;

  /// How the account writes dates on the site.
  final String? dateFormat;

  @override
  State<PagedCacheList> createState() => _PagedCacheListState();
}

class _PagedCacheListState extends State<PagedCacheList> {
  static const _pageCap = 1000;

  final _items = <Cache>[];
  final _dates = <String, String>{};
  final _scroll = ScrollController();

  int _skip = 0;
  bool _loading = false;
  bool _loadedOnce = false;
  bool _exhausted = false;
  String? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 400) _load();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading && !reset) return;
    if (reset) {
      _seq++;
      _items.clear();
      _dates.clear();
      _skip = 0;
      _exhausted = false;
      _loadedOnce = false;
      _error = null;
    }
    if (_exhausted) return;

    final seq = _seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.fetch(_skip);
      if (!mounted || seq != _seq) return;
      setState(() {
        _skip += page.caches.length;
        _dates.addAll(page.logDates);
        for (final cache in page.caches) {
          if (_items.every((item) => item.geocode != cache.geocode)) {
            _items.add(cache);
          }
        }
        final limit = page.total.clamp(0, _pageCap).toInt();
        _exhausted = page.caches.isEmpty || _items.length >= limit;
        _loadedOnce = true;
        _loading = false;
      });
    } on SessionExpiredException {
      if (!mounted || seq != _seq) return;
      setState(() => _loading = false);
      widget.onSessionExpired();
    } on Object catch (error) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = requestErrorMessage(error);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loadedOnce && _loading) {
      final text = widget.loadingText;
      if (text == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(text),
          ],
        ),
      );
    }
    if (!_loadedOnce && _error != null && _items.isEmpty) {
      return ErrorCard(message: _error!, onRetry: () => _load());
    }
    if (_loadedOnce && _items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(child: Text(widget.emptyText)),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _items.length + 1,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          if (index == _items.length) return _footer();
          final cache = _items[index];
          final resolved = cache.hasCoordinates;
          return CacheSummaryTile(
            key: ValueKey('account-${cache.geocode}'),
            cache: cache,
            distanceMeters: resolved
                ? widget.mapReference.distanceTo(cache)
                : null,
            logDate: _dates[cache.geocode],
            isPremium: widget.isPremium,
            dateFormat: widget.dateFormat,
            onTap: resolved ? () => widget.onShowOnMap(cache) : null,
          );
        },
      ),
    );
  }

  Widget _footer() {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(child: Text(_error!)),
            TextButton(onPressed: () => _load(), child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return const SizedBox(height: 16);
  }
}
