import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/map/loaded_cache_store.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const view = SearchBox(
    maxLat: 51.5,
    minLon: -2.6,
    minLat: 51.4,
    maxLon: -2.5,
  );
  final at = DateTime(2026, 11, 14, 12);
  Cache cache(String code, {double lat = 51.45, double lon = -2.55}) => Cache(
    geocode: code,
    name: code,
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: lat,
    lon: lon,
  );
  final pins = [cache('GC1')];
  final newer = [cache('GC2')];
  final cappedPins = [cache('GC3', lat: 51.451)];

  List<SearchBox> seedBigAreas(LoadedCacheStore store) {
    final boxes = <SearchBox>[];
    for (var i = 0; i < 5; i++) {
      final box = SearchBox(
        maxLat: 52.0 + i,
        minLon: -1.0,
        minLat: 51.9 + i,
        maxLon: -0.9,
      );
      boxes.add(box);
      store.storeComplete(
        box: box,
        caches: [
          for (var j = 0; j < 600; j++)
            cache('GC$i-$j', lat: box.maxLat, lon: box.maxLon),
        ],
        now: at,
      );
    }
    return boxes;
  }

  SearchBox shifted(int i) => SearchBox(
    maxLat: 52.0 + i * 0.01,
    minLon: -1.0,
    minLat: 51.9 + i * 0.01,
    maxLon: -0.9,
  );

  test('complete answers merge and dedupe by geocode', () {
    final store = LoadedCacheStore();
    store.storeComplete(box: view, caches: pins, now: at);
    store.storeComplete(
      box: view.expanded(3),
      caches: [pins.first.copyWith(userFound: true), ...newer],
      now: at.add(const Duration(minutes: 1)),
    );

    expect(store.areaCount, 2);
    final all = store.allCaches();
    expect(all.map((c) => c.geocode).toSet(), {'GC1', 'GC2'});
    expect(all, hasLength(2));
    expect(all.firstWhere((c) => c.geocode == 'GC1').userFound, isTrue);
  });

  test('cachesIn returns only located caches inside the box', () {
    final store = LoadedCacheStore();
    const premium = Cache(
      geocode: 'GCPREM',
      name: 'Members Only',
      typeId: 8,
      typeName: 'Unknown (Mystery)',
      lat: 0,
      lon: 0,
      hasCoordinates: false,
      premiumOnly: true,
    );
    store.storeComplete(
      box: view,
      caches: [...pins, cache('GCOUT', lat: 52, lon: -1), premium],
      now: at,
    );

    expect(store.cachesIn(view).map((c) => c.geocode), ['GC1']);
    expect(store.allCaches(), hasLength(3));
  });

  test('fresh coverage needs nothing, stale coverage refreshes quietly, empty is visible', () {
    final store = LoadedCacheStore();
    expect(store.fetchNeed(view, at), CacheFetchNeed.visible);

    store.storeComplete(box: view, caches: pins, now: at);
    expect(store.fetchNeed(view, at), CacheFetchNeed.none);
    expect(
      store.fetchNeed(view, at.add(const Duration(minutes: 10, seconds: 1))),
      CacheFetchNeed.quiet,
    );
  });

  test(
    'fetchPlan matches fetchNeed and missingPoint for none, quiet and visible',
    () {
      final empty = LoadedCacheStore();
      final visible = empty.fetchPlan(view, at);
      expect(visible.need, empty.fetchNeed(view, at));
      expect(visible.need, CacheFetchNeed.visible);
      expect(visible.missing, empty.missingPoint(view, at));

      final store = LoadedCacheStore()
        ..storeComplete(box: view, caches: pins, now: at);
      final fresh = store.fetchPlan(view, at);
      expect(fresh.need, store.fetchNeed(view, at));
      expect(fresh.need, CacheFetchNeed.none);
      expect(fresh.missing, store.missingPoint(view, at));
      expect(fresh.missing, isNull);

      final later = at.add(const Duration(minutes: 10, seconds: 1));
      final stale = store.fetchPlan(view, later);
      expect(stale.need, store.fetchNeed(view, later));
      expect(stale.need, CacheFetchNeed.quiet);
      expect(stale.missing, store.missingPoint(view, later));
    },
  );

  test(
    'capped answers keep their view and reach and miss ground beyond it',
    () {
      const origin = LatLng(51.45, -2.55);
      final store = LoadedCacheStore();
      store.storeCapped(
        view: view,
        box: view.expanded(3),
        origin: origin,
        caches: cappedPins,
        now: at,
      );
      expect(store.fetchNeed(view, at), CacheFetchNeed.none);

      const near = SearchBox(
        maxLat: 51.4505,
        minLon: -2.5505,
        minLat: 51.4495,
        maxLon: -2.5495,
      );
      expect(store.fetchNeed(near, at), CacheFetchNeed.none);

      const farView = SearchBox(
        maxLat: 51.55,
        minLon: -2.6,
        minLat: 51.5,
        maxLon: -2.5,
      );
      expect(store.fetchNeed(farView, at), CacheFetchNeed.visible);
      expect(store.missingPoint(farView, at)!.latitude, greaterThan(51.47));
    },
  );

  test('a partial fresh area asks for the uncovered side', () {
    final store = LoadedCacheStore();
    final west = SearchBox(
      maxLat: view.maxLat,
      minLon: view.minLon,
      minLat: view.minLat,
      maxLon: view.minLon + (view.maxLon - view.minLon) / 2,
    );
    store.storeComplete(box: west, caches: pins, now: at);

    expect(store.fetchNeed(view, at), CacheFetchNeed.visible);
    expect(store.missingPoint(view, at)!.longitude, greaterThan(west.maxLon));

    final east = SearchBox(
      maxLat: view.maxLat,
      minLon: west.maxLon,
      minLat: view.minLat,
      maxLon: view.maxLon,
    );
    store.storeComplete(box: east, caches: newer, now: at);
    expect(store.fetchNeed(view, at), CacheFetchNeed.none);
  });

  test('a refreshed area replaces the old copy and drops vanished pins', () {
    final store = LoadedCacheStore();
    store.storeComplete(box: view, caches: [...pins, ...newer], now: at);
    store.storeComplete(
      box: view,
      caches: newer,
      now: at.add(const Duration(minutes: 11)),
    );

    expect(store.allCaches().map((c) => c.geocode).toSet(), {'GC2'});
  });

  test('trim bounds stored areas when configured', () {
    final store = LoadedCacheStore(maxAreas: 2);
    for (var i = 0; i < 5; i++) {
      store.storeComplete(box: shifted(i), caches: pins, now: at);
    }
    expect(store.areaCount, greaterThan(2));

    store.trim(keep: shifted(4));
    expect(store.areaCount, lessThanOrEqualTo(2));
  });

  test('the default area cap keeps many sparse areas', () {
    final store = LoadedCacheStore();
    for (var i = 0; i < 20; i++) {
      store.storeComplete(box: shifted(i), caches: pins, now: at);
    }
    store.trim(keep: shifted(19));
    expect(store.areaCount, 20);
  });

  test('an expanded box stops at the poles', () {
    const pole = SearchBox(maxLat: 89, minLon: -10, minLat: 80, maxLon: 10);
    final box = pole.expanded(3);
    expect(box.maxLat, 90);
    expect(box.minLat, closeTo(71, 1e-9));
  });

  test('a coordinate-less premium row does not widen a capped answer', () {
    const origin = LatLng(51.45, -2.55);
    final store = LoadedCacheStore();
    store.storeCapped(
      view: view,
      box: view.expanded(3),
      origin: origin,
      caches: [
        ...cappedPins,
        const Cache(
          geocode: 'GCPREM',
          name: 'Members Only',
          typeId: 8,
          typeName: 'Unknown (Mystery)',
          lat: 0,
          lon: 0,
          hasCoordinates: false,
          premiumOnly: true,
        ),
      ],
      now: at,
    );
    const farView = SearchBox(
      maxLat: 51.55,
      minLon: -2.6,
      minLat: 51.5,
      maxLon: -2.5,
    );
    expect(store.fetchNeed(farView, at), CacheFetchNeed.visible);
  });

  test('remember adds a pin with no coverage and updateCache updates it', () {
    final store = LoadedCacheStore();
    store.remember(cache('GCJUMP'));
    expect(store.cachesIn(view).any((c) => c.geocode == 'GCJUMP'), isTrue);
    expect(store.fetchNeed(view, at), CacheFetchNeed.visible);

    store.updateCache(cache('GCJUMP').copyWith(userFound: true));
    expect(store.allCaches().single.userFound, isTrue);
  });

  test(
    'trim drops oldest off-screen areas first and keeps the current one',
    () {
      final store = LoadedCacheStore(maxCaches: 2000);
      final boxes = seedBigAreas(store);
      store.trim(keep: boxes.last);

      expect(store.cacheCount, lessThanOrEqualTo(2000));
      expect(
        store.allCaches().any((c) => c.geocode.startsWith('GC0-')),
        isFalse,
      );
      expect(
        store.allCaches().any((c) => c.geocode.startsWith('GC4-')),
        isTrue,
      );
    },
  );

  test('trim keeps an area holding the protected cache', () {
    final store = LoadedCacheStore(maxCaches: 2000);
    final boxes = seedBigAreas(store);
    store.trim(keep: boxes.last, keepGeocode: 'GC0-0');

    expect(store.allCaches().any((c) => c.geocode == 'GC0-0'), isTrue);
    expect(store.allCaches().any((c) => c.geocode.startsWith('GC1-')), isFalse);
  });

  test('remembered standalone caches are trimmed to the cache cap', () {
    final store = LoadedCacheStore(maxCaches: 3);
    for (var i = 0; i < 5; i++) {
      store.remember(cache('GC$i'));
    }
    store.trim(keep: view, keepGeocode: 'GC4');

    expect(store.cacheCount, lessThanOrEqualTo(3));
    expect(store.allCaches().any((c) => c.geocode == 'GC4'), isTrue);
    expect(store.allCaches().any((c) => c.geocode == 'GC0'), isFalse);
  });

  test('trim keeps a remembered copy newer than the area copy', () {
    final store = LoadedCacheStore(maxCaches: 2);
    store.storeComplete(box: view, caches: [cache('GC1')], now: at);
    store.remember(cache('GC1').copyWith(userFound: true));
    store.remember(cache('GC2'));
    store.remember(cache('GC3'));
    store.trim(keep: view);

    expect(store.cacheCount, lessThanOrEqualTo(2));
    expect(
      store.allCaches().firstWhere((c) => c.geocode == 'GC1').userFound,
      isTrue,
    );
  });

  test('updateCache changes every copy and remember adds a standalone pin', () {
    final store = LoadedCacheStore();
    store.storeComplete(box: view, caches: pins, now: at);
    store.storeComplete(box: view.expanded(3), caches: pins, now: at);
    store.updateCache(pins.first.copyWith(userDidNotFind: true));
    expect(
      store.allCaches().firstWhere((c) => c.geocode == 'GC1').userDidNotFind,
      isTrue,
    );
  });
}
