import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/map/map_cache_list.dart';
import 'package:geocache/widgets/cache_summary_tile.dart';
import 'package:geolocator/geolocator.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

void main() {
  const origin = (lat: 51.45, lon: -2.59);
  const premium = Cache(
    geocode: 'GCPREM',
    name: 'Locked',
    typeId: 8,
    typeName: 'Unknown (Mystery)',
    lat: 0,
    lon: 0,
    hasCoordinates: false,
    premiumOnly: true,
    estimatedDistanceMeters: 700,
  );

  Cache cacheAt(String code, double lat, {String? name, bool found = false}) =>
      Cache(
        geocode: code,
        name: name ?? code,
        typeId: 2,
        typeName: 'Traditional Cache',
        lat: lat,
        lon: -2.59,
        userFound: found,
      );

  Future<void> pumpList(WidgetTester tester, MapCacheList list) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: list)));

  test('sorts by distance and keeps meters with each row', () {
    final rows = cacheRowsByDistance([
      cacheAt('GCFAR', 51.46),
      cacheAt('GCNEAR', 51.451),
      cacheAt('GCMID', 51.455),
    ], origin);
    expect(rows.map((row) => row.cache.geocode), ['GCNEAR', 'GCMID', 'GCFAR']);
    expect(
      rows.first.meters,
      closeTo(Geolocator.distanceBetween(51.45, -2.59, 51.451, -2.59), 0.001),
    );
  });

  test('ties break by geocode and unresolved caches go last', () {
    final rows = cacheRowsByDistance([
      Cache.unresolved('GCZZZ'),
      cacheAt('GCBBB', 51.451),
      cacheAt('GCAAA', 51.451),
    ], origin);
    expect(rows.map((row) => row.cache.geocode), ['GCAAA', 'GCBBB', 'GCZZZ']);
    expect(rows.last.meters, isNull);
  });

  test('without an origin, rows sort by geocode and carry no distance', () {
    final rows = cacheRowsByDistance([
      cacheAt('GCFAR', 51.46),
      cacheAt('GCNEAR', 51.451),
    ], null);
    expect(rows.map((row) => row.cache.geocode), ['GCFAR', 'GCNEAR']);
    expect(rows.every((row) => row.meters == null), isTrue);
  });

  test('a premium row without coordinates sorts by its estimate', () {
    final rows = cacheRowsByDistance([
      cacheAt('GCFAR', 51.46),
      cacheAt('GCNEAR', 51.451),
      premium,
    ], origin);
    expect(rows.map((row) => row.cache.geocode), ['GCNEAR', 'GCPREM', 'GCFAR']);
    expect(rows[1].meters, 700);
  });

  testWidgets('a row reuses CacheSummaryTile with status and distance', (
    tester,
  ) async {
    final cache = cacheAt('GCROW', 51.45, name: 'Row cache', found: true);
    Cache? tapped;
    await pumpList(
      tester,
      MapCacheList(
        rows: [(cache: cache, meters: 120)],
        loading: false,
        onCacheTap: (value) => tapped = value,
      ),
    );
    final tile = tester.widget<CacheSummaryTile>(find.byType(CacheSummaryTile));
    expect(tile.cache, same(cache));
    expect(tile.distanceMeters, 120);
    expect(tile.showStatus, isTrue);
    await tester.tap(find.text('Row cache'));
    expect(tapped, same(cache));
  });

  testWidgets('a premium row shows its estimated distance', (tester) async {
    await pumpList(
      tester,
      MapCacheList(
        rows: [(cache: premium, meters: 700)],
        loading: false,
        onCacheTap: (_) {},
      ),
    );
    final tile = tester.widget<CacheSummaryTile>(find.byType(CacheSummaryTile));
    expect(tile.estimatedDistance, isTrue);
    expect(find.text('~700 m'), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.lock), findsOneWidget);
    expect(find.text('Premium only'), findsOneWidget);
  });

  testWidgets('an empty list tells the user how to load caches', (
    tester,
  ) async {
    await pumpList(
      tester,
      MapCacheList(rows: const [], loading: false, onCacheTap: (_) {}),
    );
    expect(find.text('No caches loaded here'), findsOneWidget);
    expect(find.text('Zoom in or pan the map to load caches.'), findsOneWidget);
  });

  testWidgets('a filtered empty list explains why and offers Clear filter', (
    tester,
  ) async {
    var cleared = 0;
    await pumpList(
      tester,
      MapCacheList(
        rows: const [],
        loading: false,
        filterActive: true,
        onClearFilter: () => cleared++,
        onCacheTap: (_) {},
      ),
    );
    expect(find.text('No caches match this filter'), findsOneWidget);
    expect(find.text('No caches loaded here'), findsNothing);
    await tester.tap(find.text('Clear filter'));
    expect(cleared, 1);
  });

  testWidgets('a loading list shows a spinner instead of the empty message', (
    tester,
  ) async {
    await pumpList(
      tester,
      MapCacheList(rows: const [], loading: true, onCacheTap: (_) {}),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('No caches loaded here'), findsNothing);
  });
}
