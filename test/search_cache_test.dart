import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/map/search_cache.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const view = SearchBox(
    maxLat: 51.5,
    minLon: -2.6,
    minLat: 51.4,
    maxLon: -2.5,
  );
  const pins = [
    Cache(
      geocode: 'GC1',
      name: 'One',
      typeId: 2,
      typeName: 'Traditional Cache',
      lat: 51.45,
      lon: -2.55,
    ),
  ];
  const newer = [
    Cache(
      geocode: 'GC2',
      name: 'Two',
      typeId: 2,
      typeName: 'Traditional Cache',
      lat: 51.45,
      lon: -2.55,
    ),
  ];
  final at = DateTime(2026, 11, 14, 12);

  test('a search box grows to three times its span around the centre', () {
    final box = view.expanded(3);
    expect(box.maxLat, closeTo(51.6, 1e-9));
    expect(box.minLat, closeTo(51.3, 1e-9));
    expect(box.maxLon, closeTo(-2.4, 1e-9));
    expect(box.minLon, closeTo(-2.7, 1e-9));
  });

  test('an expanded box stops at the poles', () {
    final box = const SearchBox(
      maxLat: 89,
      minLon: -10,
      minLat: 80,
      maxLon: 10,
    ).expanded(3);
    expect(box.maxLat, 90);
    expect(box.minLat, closeTo(71, 1e-9));
  });

  test('a view inside a searched box is answered from the cache', () {
    final cache = SearchCache();
    cache.store(view.expanded(3), pins, at);
    expect(cache.lookup(view, at.add(const Duration(minutes: 5))), same(pins));
  });

  test('a view outside every searched box misses', () {
    final cache = SearchCache();
    cache.store(view.expanded(3), pins, at);
    const far = SearchBox(
      maxLat: 52.5,
      minLon: -1.6,
      minLat: 52.4,
      maxLon: -1.5,
    );
    expect(cache.lookup(far, at), isNull);
  });

  test('a cached answer expires after ten minutes', () {
    final cache = SearchCache();
    cache.store(view.expanded(3), pins, at);
    expect(
      cache.lookup(view, at.add(const Duration(minutes: 10, seconds: 1))),
      isNull,
    );
  });

  test('the newest answer that covers the view wins', () {
    final cache = SearchCache();
    cache.store(view.expanded(3), pins, at);
    cache.store(view.expanded(3), newer, at.add(const Duration(minutes: 1)));
    expect(cache.lookup(view, at.add(const Duration(minutes: 2))), same(newer));
  });

  test('only the last eight searched boxes are kept', () {
    final cache = SearchCache();
    SearchBox square(int i) => SearchBox(
      maxLat: 52.0 + i,
      minLon: -1.0,
      minLat: 51.9 + i,
      maxLon: -0.9,
    );
    for (var i = 0; i < 9; i++) {
      cache.store(square(i), pins, at);
    }
    expect(cache.lookup(square(0), at), isNull);
    expect(cache.lookup(square(8), at), same(pins));
  });

  const origin = LatLng(51.45, -2.55);
  const cappedPins = [
    Cache(
      geocode: 'GC3',
      name: 'Three',
      typeId: 2,
      typeName: 'Traditional Cache',
      lat: 51.451,
      lon: -2.55,
    ),
  ];

  void storeCapped(SearchCache cache) => cache.storeCapped(
    view: view,
    box: view.expanded(3),
    origin: origin,
    caches: cappedPins,
    now: at,
  );

  test('a capped answer covers the view it was asked for', () {
    final cache = SearchCache();
    storeCapped(cache);
    expect(
      cache.lookup(view, at.add(const Duration(minutes: 5))),
      same(cappedPins),
    );
  });

  test('a capped answer covers a view within the pins reach', () {
    final cache = SearchCache();
    storeCapped(cache);
    const near = SearchBox(
      maxLat: 51.4505,
      minLon: -2.5505,
      minLat: 51.4495,
      maxLon: -2.5495,
    );
    expect(cache.lookup(near, at), same(cappedPins));
  });

  test('a capped answer misses a far view inside its box', () {
    final cache = SearchCache();
    storeCapped(cache);
    // Inside the 3x box, but far from the origin the pins were nearest to.
    const far = SearchBox(
      maxLat: 51.55,
      minLon: -2.6,
      minLat: 51.5,
      maxLon: -2.5,
    );
    expect(cache.lookup(far, at), isNull);
  });

  test('a coordinate-less premium row does not widen a capped answer', () {
    final cache = SearchCache();
    cache.storeCapped(
      view: view,
      box: view.expanded(3),
      origin: origin,
      caches: const [
        ...cappedPins,
        Cache(
          geocode: 'GCPREM',
          name: 'Members Only',
          typeId: 8,
          typeName: 'Unknown (Mystery)',
          lat: 0,
          lon: 0,
          hasCoordinates: false,
          premiumOnly: true,
          estimatedDistanceMeters: 1000,
        ),
      ],
      now: at,
    );
    const far = SearchBox(
      maxLat: 51.55,
      minLon: -2.6,
      minLat: 51.5,
      maxLon: -2.5,
    );
    expect(cache.lookup(far, at), isNull);
  });
}
