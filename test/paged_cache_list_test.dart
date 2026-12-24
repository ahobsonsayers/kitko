import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/account/paged_cache_list.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/map/map_reference.dart';

void main() {
  Cache cache(int n) => Cache(
    geocode: 'GC$n',
    name: 'Cache $n',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 51.45,
    lon: -2.59,
  );

  testWidgets('loads the next page when the list nears its end', (
    tester,
  ) async {
    final skips = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedCacheList(
            fetch: (skip) async {
              skips.add(skip);
              final first = skip;
              return SearchPage(
                caches: [for (var n = first; n < first + 20; n++) cache(n)],
                total: 40,
              );
            },
            emptyText: 'Nothing',
            mapReference: MapReference()..centre = (lat: 51.45, lon: -2.59),
            onShowOnMap: (_) {},
            onSessionExpired: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(skips, [0]);

    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(skips, contains(20));
  });

  testWidgets('a Basic account sees Premium only on a premium row', (
    tester,
  ) async {
    const premium = Cache(
      geocode: 'GCPREM',
      name: 'Locked',
      typeId: 2,
      typeName: 'Traditional Cache',
      lat: 0,
      lon: 0,
      hasCoordinates: false,
      premiumOnly: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedCacheList(
            fetch: (skip) async =>
                const SearchPage(caches: [premium], total: 1),
            emptyText: 'Nothing',
            mapReference: MapReference()..centre = (lat: 51.45, lon: -2.59),
            onShowOnMap: (_) {},
            onSessionExpired: () {},
            isPremium: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Premium only'), findsOneWidget);
  });

  testWidgets('shows log dates and leaves unresolved rows inert', (
    tester,
  ) async {
    var shown = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedCacheList(
            fetch: (skip) async => SearchPage(
              caches: [
                cache(1),
                Cache.unresolved('GCX', name: 'Gone Cache'),
              ],
              total: 2,
              logDates: {'GC1': '11/20/2026', 'GCX': '11/18/2026'},
            ),
            emptyText: 'Nothing',
            mapReference: MapReference()..centre = (lat: 51.45, lon: -2.59),
            onShowOnMap: (_) => shown++,
            onSessionExpired: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Logged 11/20/2026'), findsOneWidget);
    expect(find.text('Logged 11/18/2026'), findsOneWidget);

    await tester.tap(find.text('Gone Cache'));
    expect(shown, 0);

    await tester.tap(find.text('Cache 1'));
    expect(shown, 1);
  });

  testWidgets('a pull refreshes a list shorter than the screen', (
    tester,
  ) async {
    final skips = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedCacheList(
            fetch: (skip) async {
              skips.add(skip);
              return SearchPage(caches: [cache(1)], total: 1);
            },
            emptyText: 'Nothing',
            mapReference: MapReference()..centre = (lat: 51.45, lon: -2.59),
            onShowOnMap: (_) {},
            onSessionExpired: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(skips, [0]);

    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(skips, [0, 0]);
  });

  testWidgets('a pull refreshes while a page fetch is in flight', (
    tester,
  ) async {
    final skips = <int>[];
    final pending = Completer<SearchPage>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedCacheList(
            fetch: (skip) {
              skips.add(skip);
              if (skip == 20) return pending.future;
              return Future.value(
                SearchPage(
                  caches: [for (var n = skip; n < skip + 20; n++) cache(n)],
                  total: 60,
                ),
              );
            },
            emptyText: 'Nothing',
            mapReference: MapReference()..centre = (lat: 51.45, lon: -2.59),
            onShowOnMap: (_) {},
            onSessionExpired: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(skips, [0, 20]);

    await tester.drag(find.byType(ListView), const Offset(0, 5000));
    await tester.pump();
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(skips, [0, 20, 0]);
    pending.complete(SearchPage(caches: const [], total: 60));
  });

  testWidgets('an empty list can still be pulled to refresh', (tester) async {
    final skips = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedCacheList(
            fetch: (skip) async {
              skips.add(skip);
              return SearchPage(caches: const [], total: 0);
            },
            emptyText: 'Nothing',
            mapReference: MapReference()..centre = (lat: 51.45, lon: -2.59),
            onShowOnMap: (_) {},
            onSessionExpired: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Nothing'), findsOneWidget);
    expect(skips, [0]);

    await tester.fling(find.text('Nothing'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(skips, [0, 0]);
  });

  testWidgets('stops at the site cap when more pages exist', (tester) async {
    final skips = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedCacheList(
            fetch: (skip) async {
              skips.add(skip);
              return SearchPage(
                caches: [for (var n = skip; n < skip + 50; n++) cache(n)],
                total: 5000,
              );
            },
            emptyText: 'Nothing',
            mapReference: MapReference()..centre = (lat: 51.45, lon: -2.59),
            onShowOnMap: (_) {},
            onSessionExpired: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    for (var i = 0; i < 25; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -100000));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
    }

    expect(skips, hasLength(20));
    expect(skips.last, 950);
  });
}
