import 'package:flutter/foundation.dart';

import '../api/cache.dart';

/// A request to move the map somewhere.
sealed class MapFocusRequest {
  const MapFocusRequest();
}

/// Show one cache and open its card.
class CacheFocusRequest extends MapFocusRequest {
  const CacheFocusRequest(this.cache);

  final Cache cache;
}

/// Centre the map on a place without a card.
class PlaceFocusRequest extends MapFocusRequest {
  const PlaceFocusRequest({required this.lat, required this.lon});

  final double lat;
  final double lon;
}

/// Centre the map on a coordinate and show a red pin.
class CoordinateFocusRequest extends MapFocusRequest {
  const CoordinateFocusRequest({required this.lat, required this.lon});

  final double lat;
  final double lon;
}

/// Asks the map to centre on a cache, a place or a coordinate.
class MapFocusController extends ValueNotifier<MapFocusRequest?> {
  MapFocusController() : super(null);

  /// A new request notifies even when it carries the same cache.
  void show(Cache cache) => value = CacheFocusRequest(cache);

  void showPlace({required double lat, required double lon}) =>
      value = PlaceFocusRequest(lat: lat, lon: lon);

  void showCoordinate({required double lat, required double lon}) =>
      value = CoordinateFocusRequest(lat: lat, lon: lon);

  /// Closes the open card; used when leaving the map tab.
  void close() => value = null;
}
