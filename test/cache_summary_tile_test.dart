import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/map/cache_pin.dart';
import 'package:geocache/widgets/cache_summary_tile.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

void main() {
  const cache = Cache(
    geocode: 'GC1234',
    name: 'A cache by the bridge',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 51.45,
    lon: -2.59,
  );

  const premiumCache = Cache(
    geocode: 'GC9XKQ2',
    name: 'Members Only',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 0,
    lon: 0,
    hasCoordinates: false,
    premiumOnly: true,
  );

  const dnfCache = Cache(
    geocode: 'GC5678',
    name: 'A cache you missed',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 51.45,
    lon: -2.59,
    userDidNotFind: true,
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

  testWidgets('a premium row marks the cache as Premium', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(cache: premiumCache, onTap: () {}),
        ),
      ),
    );

    expect(find.byIcon(PhosphorIconsFill.crown), findsOneWidget);
    expect(find.text('Premium'), findsOneWidget);
  });

  testWidgets('a Basic account is told the cache is Premium only', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(
            cache: premiumCache,
            isPremium: false,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(find.byIcon(PhosphorIconsFill.lock), findsOneWidget);
    expect(find.text('Premium only'), findsOneWidget);
  });

  testWidgets('a premium mark sits under the type and code', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(
            cache: premiumCache,
            isPremium: false,
            onTap: () {},
          ),
        ),
      ),
    );

    final facts = tester.getRect(find.text('Traditional Cache · GC9XKQ2'));
    final mark = tester.getRect(find.text('Premium only'));
    expect(mark.top, greaterThanOrEqualTo(facts.bottom));
    expect(mark.left, greaterThan(facts.left));
  });

  testWidgets('the premium mark is a small shadowed badge', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(
            cache: premiumCache,
            isPremium: false,
            onTap: () {},
          ),
        ),
      ),
    );

    final badge = tester.widget<Container>(
      find.byKey(const ValueKey('premium-mark')),
    );
    final decoration = badge.decoration! as BoxDecoration;
    expect(decoration.boxShadow, isNotEmpty);
    expect(decoration.borderRadius, isNotNull);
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

  testWidgets('prefixes an estimated distance with a tilde', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(
            cache: premiumCache,
            distanceMeters: 700,
            estimatedDistance: true,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(find.text('~700 m'), findsOneWidget);
  });

  testWidgets('shows the log date under the facts', (tester) async {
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

  testWidgets('a day-first device writes the log date its own way', (
    tester,
  ) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'GB',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);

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

    expect(find.text('Logged 20/11/2026'), findsOneWidget);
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

  testWidgets('shows no status face by default', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(cache: dnfCache, onTap: () {}),
        ),
      ),
    );

    expect(find.byType(StatusFace), findsNothing);
  });

  testWidgets('marks a Did Not Find row red when asked', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(
            cache: dnfCache,
            onTap: () {},
            showStatus: true,
          ),
        ),
      ),
    );

    expect(find.byType(StatusFace), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(PhosphorIconsFill.smileySad));
    expect(icon.color, dnfFaceColor);
    expect(icon.semanticLabel, 'Did not find');
  });

  testWidgets('marks a found row green when asked', (tester) async {
    const found = Cache(
      geocode: 'GC9012',
      name: 'A cache you found',
      typeId: 2,
      typeName: 'Traditional Cache',
      lat: 51.45,
      lon: -2.59,
      userFound: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CacheSummaryTile(cache: found, onTap: () {}, showStatus: true),
        ),
      ),
    );

    final icon = tester.widget<Icon>(find.byIcon(PhosphorIconsFill.smiley));
    expect(icon.color, foundFaceColor);
    expect(icon.semanticLabel, 'Found');
  });
}
