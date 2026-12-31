import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Where the map was when the app last went to the background. Zoom is not
/// kept: the app always opens at the same zoom, north-up.
typedef MapView = ({double lat, double lon});

abstract interface class MapViewStore {
  /// The stored view, or null when none was saved or it cannot be read.
  Future<MapView?> read();

  /// Replaces the stored view; a failed write costs the next launch's start.
  Future<void> save(MapView view);

  /// Forgets the stored view so the next boot starts fresh.
  Future<void> clear();
}

/// The view in shared preferences, under one key.
class SharedPreferencesMapViewStore implements MapViewStore {
  static const _key = 'map.view';

  @override
  Future<MapView?> read() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final lat = json['lat'];
      final lon = json['lon'];
      if (lat is! num || lon is! num) return null;
      if (!lat.isFinite || !lon.isFinite) return null;
      if (lat.abs() > 90 || lon.abs() > 180) return null;
      return (lat: lat.toDouble(), lon: lon.toDouble());
    } on Object {
      // Unreadable storage is no stored view, not a boot failure.
      return null;
    }
  }

  @override
  Future<void> save(MapView view) async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode({'lat': view.lat, 'lon': view.lon}),
      );
    } on Object {
      // A failed save must not break backgrounding.
    }
  }

  @override
  Future<void> clear() async {
    try {
      await (await SharedPreferences.getInstance()).remove(_key);
    } on Object {
      // A failed clear costs privacy on the next boot, not a crash.
    }
  }
}
