import 'package:kitko/api/cache.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// What the map still needs for a settled view.
enum CacheFetchNeed { none, quiet, visible }

class CacheFetchPlan {
  const CacheFetchPlan(this.need, this.missing);
  final CacheFetchNeed need;
  final LatLng? missing;
}

class _Area {
  _Area({
    required this.box,
    required this.view,
    required this.coversView,
    required this.coversPoint,
    required this.caches,
    required this.at,
    required this.order,
  });

  final SearchBox box;
  final SearchBox? view;
  final bool Function(SearchBox view) coversView;
  final bool Function(double lat, double lon) coversPoint;
  final List<Cache> caches;
  final DateTime at;
  final int order;

  bool isFresh(DateTime now, Duration ttl) => now.difference(at) <= ttl;

  _Area withCaches(List<Cache> updated) => _Area(
    box: box,
    view: view,
    coversView: coversView,
    coversPoint: coversPoint,
    caches: List.unmodifiable(updated),
    at: at,
    order: order,
  );
}

/// Loaded viewport answers for the app run, bounded by cache count.
///
/// Areas stay after their freshness window so pins can show at once. A fresh
/// cover answers without a request, a stale cover refreshes quietly, and
/// missing ground loads visibly.
class LoadedCacheStore {
  LoadedCacheStore({
    this.ttl = const Duration(minutes: 10),
    this.maxCaches = 2000,
    this.maxAreas = 2000,
  });

  final Duration ttl;
  final int maxCaches;
  final int maxAreas;

  final List<_Area> _areas = [];
  final Map<String, ({Cache cache, int order})> _standalone = {};
  int _nextOrder = 0;

  int get areaCount => _areas.length;

  int get cacheCount {
    final codes = <String>{};
    for (final area in _areas) {
      for (final cache in area.caches) {
        codes.add(cache.geocode.toUpperCase());
      }
    }
    codes.addAll(_standalone.keys);
    return codes.length;
  }

  void _addArea({
    required SearchBox box,
    required SearchBox? view,
    required bool Function(SearchBox) coversView,
    required bool Function(double lat, double lon) coversPoint,
    required List<Cache> caches,
    required DateTime now,
    required bool Function(_Area) replaces,
  }) {
    _areas.removeWhere(replaces);
    _areas.add(
      _Area(
        box: box,
        view: view,
        coversView: coversView,
        coversPoint: coversPoint,
        caches: List.unmodifiable(caches),
        at: now,
        order: _nextOrder++,
      ),
    );
  }

  void storeComplete({
    required SearchBox box,
    required List<Cache> caches,
    required DateTime now,
  }) {
    _addArea(
      box: box,
      view: box,
      coversView: (view) => box.contains(view),
      coversPoint: (lat, lon) => _inBox(box, lat, lon),
      caches: caches,
      now: now,
      replaces: (area) => area.box == box,
    );
  }

  void storeCapped({
    required SearchBox view,
    required SearchBox box,
    required LatLng origin,
    required List<Cache> caches,
    required DateTime now,
  }) {
    final reach = _reach(origin, caches);
    bool coversView(SearchBox other) {
      if (other == view) return true;
      if (!box.contains(other)) return false;
      return _corners(other).every(
        (corner) =>
            _distance(origin, corner.latitude, corner.longitude) <= reach,
      );
    }

    bool coversPoint(double lat, double lon) {
      if (_inBox(view, lat, lon)) return true;
      if (!_inBox(box, lat, lon)) return false;
      return _distance(origin, lat, lon) <= reach;
    }

    _addArea(
      box: box,
      view: view,
      coversView: coversView,
      coversPoint: coversPoint,
      caches: caches,
      now: now,
      replaces: (area) => area.view == view && area.box == box,
    );
  }

  void remember(Cache cache) {
    _standalone[cache.geocode.toUpperCase()] = (
      cache: cache,
      order: _nextOrder++,
    );
  }

  void updateCache(Cache cache) {
    final key = cache.geocode.toUpperCase();
    var inAreas = false;
    for (var a = 0; a < _areas.length; a++) {
      final area = _areas[a];
      final updated = [...area.caches];
      var changed = false;
      for (var i = 0; i < updated.length; i++) {
        if (updated[i].geocode.toUpperCase() == key) {
          updated[i] = cache;
          changed = true;
        }
      }
      if (changed) {
        inAreas = true;
        _areas[a] = area.withCaches(updated);
      }
    }
    if (_standalone.containsKey(key)) {
      _standalone[key] = (cache: cache, order: _nextOrder++);
    } else if (!inAreas) {
      remember(cache);
    }
  }

  List<Cache> allCaches() => _unique().map((item) => item.cache).toList();

  List<Cache> cachesIn(SearchBox view) => _unique(
    where: (cache) =>
        cache.hasCoordinates && _inBox(view, cache.lat, cache.lon),
  ).map((item) => item.cache).toList();

  CacheFetchPlan fetchPlan(SearchBox view, DateTime now) {
    final missing = missingPoint(view, now);
    if (missing == null) {
      return const CacheFetchPlan(CacheFetchNeed.none, null);
    }
    final need = _areas.any((area) => area.coversView(view))
        ? CacheFetchNeed.quiet
        : CacheFetchNeed.visible;
    return CacheFetchPlan(need, missing);
  }

  CacheFetchNeed fetchNeed(SearchBox view, DateTime now) =>
      fetchPlan(view, now).need;

  LatLng? missingPoint(SearchBox view, DateTime now) {
    final fresh = [
      for (final area in _areas)
        if (area.isFresh(now, ttl)) area,
    ];
    for (var latStep = 0; latStep <= 4; latStep++) {
      final lat = view.minLat + (view.maxLat - view.minLat) * latStep / 4;
      for (var lonStep = 0; lonStep <= 4; lonStep++) {
        final lon = view.minLon + (view.maxLon - view.minLon) * lonStep / 4;
        final covered = fresh.any((area) => area.coversPoint(lat, lon));
        if (!covered) return LatLng(lat, lon);
      }
    }
    return null;
  }

  void trim({required SearchBox keep, String? keepGeocode}) {
    final keepKey = keepGeocode?.toUpperCase();
    while (_areas.length > maxAreas || cacheCount > maxCaches) {
      final index = _areas.indexWhere(
        (area) =>
            !area.coversView(keep) &&
            !area.caches.any((cache) => cache.geocode.toUpperCase() == keepKey),
      );
      if (index >= 0) {
        _areas.removeAt(index);
        continue;
      }
      if (cacheCount <= maxCaches) break;
      final areaCodes = <String>{
        for (final area in _areas)
          for (final cache in area.caches) cache.geocode.toUpperCase(),
      };
      String? oldestKey;
      int? oldestOrder;
      for (final entry in _standalone.entries) {
        if (entry.key == keepKey || areaCodes.contains(entry.key)) continue;
        if (oldestOrder == null || entry.value.order < oldestOrder) {
          oldestKey = entry.key;
          oldestOrder = entry.value.order;
        }
      }
      if (oldestKey == null) break;
      _standalone.remove(oldestKey);
    }
  }

  List<({Cache cache, int order})> _unique({
    bool Function(Cache cache)? where,
  }) {
    final byCode = <String, ({Cache cache, int order})>{};
    for (final item in _standalone.values) {
      if (where == null || where(item.cache)) {
        _pickNewest(byCode, item.cache, item.order);
      }
    }
    for (final area in _areas) {
      for (final cache in area.caches) {
        if (where == null || where(cache)) {
          _pickNewest(byCode, cache, area.order);
        }
      }
    }
    return byCode.values.toList();
  }

  void _pickNewest(
    Map<String, ({Cache cache, int order})> byCode,
    Cache cache,
    int order,
  ) {
    final key = cache.geocode.toUpperCase();
    final previous = byCode[key];
    if (previous == null || order >= previous.order) {
      byCode[key] = (cache: cache, order: order);
    }
  }
}

bool _inBox(SearchBox box, double lat, double lon) =>
    lat <= box.maxLat &&
    lat >= box.minLat &&
    lon >= box.minLon &&
    lon <= box.maxLon;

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
