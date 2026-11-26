import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/widgets/cache_summary_tile.dart';

void main() {
  const cache = Cache(
    geocode: 'GC1234',
    name: 'A cache by the bridge',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 51.45,
    lon: -2.59,
  );

  testWidgets('shows the cache facts and the distance', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(
            cache: cache,
            distanceMeters: 1549,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(find.text('A cache by the bridge'), findsOneWidget);
    expect(find.text('Traditional Cache · GC1234'), findsOneWidget);
    expect(find.text('1.5 km'), findsOneWidget);
  });

  testWidgets('omits the distance when it is unknown', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(cache: cache, onTap: () {}),
        ),
      ),
    );

    expect(find.text('1.5 km'), findsNothing);
  });

  testWidgets('shows the raw log date under the facts', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(
            cache: cache,
            logDate: '11/20/2026',
            onTap: () {},
          ),
        ),
      ),
    );

    expect(find.text('Logged 11/20/2026'), findsOneWidget);
  });

  testWidgets('reports a tap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(cache: cache, onTap: () => taps++),
        ),
      ),
    );

    await tester.tap(find.text('A cache by the bridge'));

    expect(taps, 1);
  });
}
