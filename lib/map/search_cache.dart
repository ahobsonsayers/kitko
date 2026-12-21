import 'package:geocache/api/cache.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// One stored search answer: what it may answer, when, and its pins.
class _Entry {
  _Entry(this.covers, this.caches, this.at);

  final bool Function(SearchBox view) covers;
  final List<Cache> caches;
  final DateTime at;
}

/// The last few viewport searches, kept briefly.
///
/// The map searches a box larger than the screen, so panning back over ground
/// already seen is answered here instead of with another request. The site
/// rate-limits aggressive clients; this is the first defence.
class SearchCache {
  SearchCache({this.ttl = const Duration(minutes: 10), this.maxEntries = 8});

  /// How long an answer stays usable.
  final Duration ttl;

  /// How many searched boxes are kept, oldest evicted first.
  final int maxEntries;

  final List<_Entry> _entries = [];

  /// The newest unexpired answer whose covered ground holds [view], or null.
  List<Cache>? lookup(SearchBox view, DateTime now) {
    for (final entry in _entries.reversed) {
      if (now.difference(entry.at) > ttl) continue;
      if (entry.covers(view)) return entry.caches;
    }
    return null;
  }

  /// Stores [caches] as the complete answer for [box].
  void store(SearchBox box, List<Cache> caches, DateTime now) {
    _add(_Entry((view) => box.contains(view), caches, now));
  }

  /// Stores a capped answer: the [caches] are the nearest to [origin] inside
  /// [box]. It answers [view] and any view within that box and the pins'
  /// reach of [origin].
  void storeCapped({
    required SearchBox view,
    required SearchBox box,
    required LatLng origin,
    required List<Cache> caches,
    required DateTime now,
  }) {
    final reach = _reach(origin, caches);
    bool covers(SearchBox other) {
      if (other == view) return true;
      if (!box.contains(other)) return false;
      return _corners(other).every(
        (corner) =>
            _distance(origin, corner.latitude, corner.longitude) <= reach,
      );
    }

    _add(_Entry(covers, caches, now));
  }

  void _add(_Entry entry) {
    _entries.removeWhere((stored) => entry.at.difference(stored.at) > ttl);
    _entries.add(entry);
    while (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
  }
}

double _reach(LatLng origin, List<Cache> caches) {
  var reach = 0.0;
  for (final cache in caches) {
    if (!cache.hasCoordinates) continue;
    final distance = _distance(origin, cache.lat, cache.lon);
    if (distance > reach) reach = distance;
  }
  return reach;
}

double _distance(LatLng origin, double lat, double lon) =>
    Geolocator.distanceBetween(origin.latitude, origin.longitude, lat, lon);

Iterable<LatLng> _corners(SearchBox box) sync* {
  yield LatLng(box.maxLat, box.minLon);
  yield LatLng(box.maxLat, box.maxLon);
  yield LatLng(box.minLat, box.minLon);
  yield LatLng(box.minLat, box.maxLon);
}
