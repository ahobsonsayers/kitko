import 'package:geolocator/geolocator.dart';

import '../api/cache.dart';

/// The map's last known position, shared with the list tabs.
///
/// [centre] is where the camera sits (search origin); [user] is the device fix
/// (distance origin). Both are null until the map knows them.
class MapReference {
  ({double lat, double lon})? centre;
  ({double lat, double lon})? user;

  /// The distance from the user (or the camera when there is no fix) to
  /// [cache], or null when neither point is known or the cache has no
  /// position (a Premium cache on a basic account).
  double? distanceTo(Cache cache) {
    if (!cache.hasCoordinates) return null;
    final origin = user ?? centre;
    if (origin == null) return null;
    return Geolocator.distanceBetween(
      origin.lat,
      origin.lon,
      cache.lat,
      cache.lon,
    );
  }
}
