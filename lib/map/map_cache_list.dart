import 'package:flutter/material.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/widgets/cache_summary_tile.dart';
import 'package:geolocator/geolocator.dart';

/// The loaded caches with their distance from [origin], nearest first.
///
/// A cache without coordinates uses its estimated distance. Without [origin],
/// a located cache has no distance. Rows without one sort last by geocode.
List<({Cache cache, double? meters})> cacheRowsByDistance(
  Iterable<Cache> caches,
  ({double lat, double lon})? origin,
) {
  double? metersFor(Cache cache) {
    if (!cache.hasCoordinates) return cache.estimatedDistanceMeters;
    if (origin == null) return null;
    return Geolocator.distanceBetween(
      origin.lat,
      origin.lon,
      cache.lat,
      cache.lon,
    );
  }

  final rows = [
    for (final cache in caches) (cache: cache, meters: metersFor(cache)),
  ];
  rows.sort((a, b) {
    final byDistance = (a.meters ?? double.infinity).compareTo(
      b.meters ?? double.infinity,
    );
    return byDistance != 0
        ? byDistance
        : a.cache.geocode.compareTo(b.cache.geocode);
  });
  return rows;
}

/// The map's list view: the caches already loaded by the map, nearest first.
class MapCacheList extends StatelessWidget {
  const MapCacheList({
    super.key,
    required this.rows,
    required this.loading,
    required this.onCacheTap,
    this.filterActive = false,
    this.onClearFilter,
  });

  final List<({Cache cache, double? meters})> rows;
  final bool loading;
  final ValueChanged<Cache> onCacheTap;

  /// Whether a non-default filter is hiding every loaded cache.
  final bool filterActive;
  final VoidCallback? onClearFilter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = MediaQuery.paddingOf(context).top + 68;
    return Material(
      color: theme.colorScheme.surface,
      child: rows.isEmpty
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, top, 24, 16),
                child: Center(
                  child: loading
                      ? const CircularProgressIndicator()
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              filterActive
                                  ? 'No caches match this filter'
                                  : 'No caches loaded here',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              filterActive
                                  ? 'Adjust or clear the filter to see loaded caches.'
                                  : 'Zoom in or pan the map to load caches.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            if (filterActive && onClearFilter != null) ...[
                              const SizedBox(height: 16),
                              OutlinedButton(
                                key: const ValueKey('clear-filter'),
                                onPressed: onClearFilter,
                                child: const Text('Clear filter'),
                              ),
                            ],
                          ],
                        ),
                ),
              ),
            )
          : ListView.separated(
              padding: EdgeInsets.only(top: top, bottom: 16),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final row = rows[index];
                final cache = row.cache;
                final noCoordinates = !cache.hasCoordinates;
                return CacheSummaryTile(
                  key: ValueKey('map-list-${cache.geocode}'),
                  cache: cache,
                  distanceMeters: row.meters,
                  estimatedDistance: noCoordinates && row.meters != null,
                  isPremium: cache.premiumOnly && noCoordinates ? false : null,
                  showStatus: true,
                  onTap: () => onCacheTap(cache),
                );
              },
            ),
    );
  }
}
