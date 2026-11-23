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
  });

  /// Fetches the page starting at [skip].
  final Future<SearchPage> Function(int skip) fetch;
  final String emptyText;
  final MapReference mapReference;
  final ValueChanged<Cache> onShowOnMap;
  final VoidCallback onSessionExpired;

  @override
  State<PagedCacheList> createState() => _PagedCacheListState();
}

class _PagedCacheListState extends State<PagedCacheList> {
  static const _pageCap = 1000;

  final _items = <Cache>[];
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
    if (_loading) return;
    if (reset) {
      _seq++;
      _items.clear();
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
      return const Center(child: CircularProgressIndicator());
    }
    if (!_loadedOnce && _error != null && _items.isEmpty) {
      return ErrorCard(message: _error!, onRetry: () => _load());
    }
    if (_loadedOnce && _items.isEmpty) {
      return Center(child: Text(widget.emptyText));
    }

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        controller: _scroll,
        itemCount: _items.length + 1,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          if (index == _items.length) return _footer();
          final cache = _items[index];
          return CacheSummaryTile(
            key: ValueKey('account-${cache.geocode}'),
            cache: cache,
            distanceMeters: widget.mapReference.distanceTo(cache),
            onTap: () => widget.onShowOnMap(cache),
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
