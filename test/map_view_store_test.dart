import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/map_view_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('nothing stored reads as no view', () async {
    expect(await SharedPreferencesMapViewStore().read(), isNull);
  });

  test('a saved view reads back from a new store instance', () async {
    await SharedPreferencesMapViewStore().save((lat: 51.45, lon: -2.59));

    expect(await SharedPreferencesMapViewStore().read(), (
      lat: 51.45,
      lon: -2.59,
    ));
  });

  test('a second save replaces the first', () async {
    final store = SharedPreferencesMapViewStore();
    await store.save((lat: 51.45, lon: -2.59));
    await store.save((lat: 48.86, lon: 2.35));

    expect(await store.read(), (lat: 48.86, lon: 2.35));
  });

  test('a corrupt stored view is ignored', () async {
    for (final raw in ['not json', '[]', '{"lat": "x", "lon": 0}', '{}']) {
      SharedPreferences.setMockInitialValues({'map.view': raw});

      expect(await SharedPreferencesMapViewStore().read(), isNull, reason: raw);
    }
  });

  test('an impossible stored position is ignored', () async {
    for (final raw in [
      '{"lat": 91, "lon": 0}',
      '{"lat": 0, "lon": 181}',
      '{"lat": "NaN", "lon": 0}',
    ]) {
      SharedPreferences.setMockInitialValues({'map.view': raw});

      expect(await SharedPreferencesMapViewStore().read(), isNull, reason: raw);
    }
  });
}
