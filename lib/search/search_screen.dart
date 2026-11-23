import 'dart:async';

import 'package:flutter/material.dart';

import '../api/cache.dart';
import '../api/error_message.dart';
import '../api/geocaching_client.dart';
import '../map/map_reference.dart';
import '../widgets/cache_summary_tile.dart';

/// Searches cache names near the map centre, or resolves a GC code.
///
/// A value shaped like a GC code is looked up directly; anything else is a
/// keyword search. A missed code offers to run the same text as a name.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.client,
    required this.mapReference,
    required this.onShowOnMap,
    required this.onSessionExpired,
  });

  final GeocachingClient client;
  final MapReference mapReference;
  final ValueChanged<Cache> onShowOnMap;
  final VoidCallback onSessionExpired;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  List<Cache>? _results;
  String? _error;
  bool _loading = false;
  int _seq = 0;

  /// The code whose lookup failed, so the error can offer a name search.
  String? _failedCode;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  String get _query => _controller.text.trim();

  String get _hint {
    if (_query.isEmpty) return 'Type a cache name or GC code';
    if (isGcCode(_query)) return 'GC code';
    return 'Name near the map centre';
  }

  Future<void> _submit({bool asName = false}) async {
    final query = _query;
    if (query.isEmpty) {
      setState(() {
        _results = const [];
        _error = null;
        _failedCode = null;
      });
      return;
    }

    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
      _failedCode = null;
      _results = null;
    });

    try {
      if (!asName && isGcCode(query)) {
        final centre = widget.mapReference.centre;
        final cache = await widget.client.lookupCode(
          query,
          lat: centre?.lat,
          lon: centre?.lon,
        );
        if (!mounted || seq != _seq) return;
        setState(() {
          _results = [cache];
          _loading = false;
        });
        return;
      }

      final centre = widget.mapReference.centre;
      if (centre == null) {
        throw const _NoMapPosition();
      }
      final page = await widget.client.searchByName(
        query: query,
        lat: centre.lat,
        lon: centre.lon,
      );
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = page.caches;
        _loading = false;
      });
    } on _NoMapPosition {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = 'The map has no position yet — wait for a fix, then search';
        _loading = false;
      });
    } on CacheLookupException catch (error) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = error.message;
        _failedCode = query;
        _loading = false;
      });
    } on SessionExpiredException {
      if (!mounted) return;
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
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'Cache name or GC code',
                helperText: _hint,
                prefixIcon: Icon(isGcCode(_query) ? Icons.tag : Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: () {
                          _controller.clear();
                          setState(() {
                            _results = null;
                            _error = null;
                          });
                        },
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
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (_failedCode != null)
                        TextButton(
                          onPressed: () => _submit(asName: true),
                          child: const Text('Search as name instead'),
                        ),
                      FilledButton(
                        onPressed: () => _submit(),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final results = _results;
    if (results == null) {
      return Center(
        child: Text(
          'Search by cache name or GC code',
          style: theme.textTheme.bodyLarge,
        ),
      );
    }
    if (results.isEmpty) {
      return Center(
        child: Text('No caches found', style: theme.textTheme.bodyLarge),
      );
    }
    return ListView.separated(
      itemCount: results.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final cache = results[index];
        return CacheSummaryTile(
          key: ValueKey('search-${cache.geocode}'),
          cache: cache,
          distanceMeters: widget.mapReference.distanceTo(cache),
          onTap: () => widget.onShowOnMap(cache),
        );
      },
    );
  }
}

class _NoMapPosition implements Exception {
  const _NoMapPosition();
}
