import 'package:flutter/foundation.dart';

import '../api/cache.dart';

/// A request to show one cache on the map.
class MapFocusRequest {
  const MapFocusRequest(this.cache);

  final Cache cache;
}

/// Asks the map to centre on a cache and open its card.
class MapFocusController extends ValueNotifier<MapFocusRequest?> {
  MapFocusController() : super(null);

  /// A new request notifies even when it carries the same cache.
  void show(Cache cache) => value = MapFocusRequest(cache);

  /// Closes the open card; used when leaving the map tab.
  void close() => value = null;
}
