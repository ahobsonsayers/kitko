import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:kitko/map/cache_pin.dart';
import 'package:kitko/map/map_cache_list.dart';
import 'package:kitko/map/map_credit.dart';
import 'package:kitko/map/map_filter_button.dart';
import 'package:kitko/map/map_focus.dart';
import 'package:kitko/map/loaded_cache_store.dart';
import 'package:kitko/map/map_screen.dart';
import 'package:kitko/map/map_view_store.dart';
import 'package:kitko/map/pin_popup.dart';
import 'package:kitko/map/user_dot.dart';
import 'package:kitko/widgets/cache_summary_tile.dart';
import 'package:geolocator/geolocator.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

import 'support/fake_geolocator.dart';
import 'support/fake_view_store.dart';
import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final fixtureRaw = File('test/fixtures/search_response.json')
      .readAsStringSync();

  /// A client with a logged-in session behind the given HTTP client.
  Future<GeocachingClient> clientWithHttp(MockClient httpClient) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'x'});
    return GeocachingClient(session, client: httpClient);
  }

  Future<GeocachingClient> clientWith(
    String body, {
    int searchStatus = 200,
    List<Request>? requests,
  }) async => clientWithHttp(
    mockClient(body: body, searchStatus: searchStatus, requests: requests),
  );

  void usePhone(WidgetTester tester, {Size size = const Size(360, 720)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> openFilter(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('map-filter-button')));
    await tester.pumpAndSettle();
  }

  List<String> listCodes(WidgetTester tester) => tester
      .widgetList<CacheSummaryTile>(find.byType(CacheSummaryTile))
      .map((tile) => tile.cache.geocode)
      .toList();

  Future<void> excludeEventType(WidgetTester tester) async {
    await openFilter(tester);
    await tester.tap(find.byKey(const ValueKey('filter-cache-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-type-6')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-type-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();
  }

  /// The search requests of a client, without the token requests.
  List<Request> searchRequests(List<Request> requests) =>
      requests.where((r) => r.url.path.contains('/search/')).toList();

  /// Disposes the map so its timers are cancelled before the test ends.
  Future<void> unmount(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  Future<void> pumpScreen(
    WidgetTester tester, {
    required GeocachingClient client,
    Stream<PositionFix> Function()? positions,
    bool visible = true,
    required VoidCallback onSessionExpired,
    MapView? initialView,
    MapViewStore? viewStore,
    MapFocusController? focus,
    Stream<double?> Function()? heading,
    LoadedCacheStore? cacheStore,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: client,
          onSessionExpired: onSessionExpired,
          visible: visible,
          positionStream:
              positions ??
              () => Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
          mapLayer: const SizedBox.shrink(),
          initialView: initialView,
          viewStore: viewStore,
          focus: focus,
          headingStream: heading,
          cacheStore: cacheStore,
        ),
      ),
    );
    // Let the client futures resolve and the marker layer build.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  MapController controllerOf(WidgetTester tester) =>
      tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;

  UserDot userDotOf(WidgetTester tester) =>
      tester.widget<UserDot>(find.byType(UserDot));

  /// The markers the cluster layer would draw.
  List<Marker> clusterMarkersOf(WidgetTester tester) => tester
      .widget<MarkerClusterLayerWidget>(find.byType(MarkerClusterLayerWidget))
      .options
      .markers;

  Future<void> zoomTo(WidgetTester tester, double zoom) async {
    controllerOf(tester).move(const LatLng(51.45, -2.59), zoom);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
  }

  const coverBox = SearchBox(
    maxLat: 51.6,
    minLon: -2.7,
    minLat: 51.3,
    maxLon: -2.5,
  );

  Cache mapCache(String code, {double lat = 51.45, double lon = -2.59}) =>
      Cache(
        geocode: code,
        name: code,
        typeId: 2,
        typeName: 'Traditional Cache',
        lat: lat,
        lon: lon,
      );

  LoadedCacheStore cachedStore(
    Iterable<Cache> caches, {
    SearchBox box = coverBox,
    bool stale = false,
    int? maxCaches,
  }) {
    final store = LoadedCacheStore(maxCaches: maxCaches ?? 2000);
    store.storeComplete(
      box: box,
      caches: caches.toList(),
      now: stale
          ? DateTime.now().subtract(const Duration(minutes: 11))
          : DateTime.now(),
    );
    return store;
  }

  Map<String, Object> jsonPin(String code, double lat, double lon) => {
    'code': code,
    'name': code,
    'geocacheType': 2,
    'postedCoordinates': {'latitude': lat, 'longitude': lon},
  };

  Response searchResponse(List<Map<String, Object>> results) =>
      Response(jsonEncode({'total': results.length, 'results': results}), 200);

  Future<void> moveMap(
    WidgetTester tester,
    LatLng centre, {
    double zoom = 14,
  }) async {
    controllerOf(tester).move(centre, zoom);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> settleResponse(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// A point [distance] from [center] at [degrees] around it.
  Offset polar(Offset center, double distance, double degrees) {
    final radians = degrees * math.pi / 180;
    return center +
        Offset(math.cos(radians) * distance, math.sin(radians) * distance);
  }

  /// Two fingers [distance] either side of [center], as a live gesture.
  Future<({TestGesture first, TestGesture second})> startPinch(
    WidgetTester tester,
    Offset center,
    double distance,
  ) async {
    final first = await tester.startGesture(polar(center, distance, 0));
    final second = await tester.startGesture(polar(center, distance, 180));
    await tester.pump();
    return (first: first, second: second);
  }

  /// Moves the pair around [center], [distance] out and turned by [degrees].
  Future<void> movePinch(
    WidgetTester tester,
    ({TestGesture first, TestGesture second}) fingers,
    Offset center,
    double distance,
    double degrees,
  ) async {
    await fingers.first.moveTo(polar(center, distance, degrees));
    await fingers.second.moveTo(polar(center, distance, 180 + degrees));
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> endPinch(
    WidgetTester tester,
    ({TestGesture first, TestGesture second}) fingers,
  ) async {
    await fingers.first.up();
    await fingers.second.up();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('the placeholder centre is neutral, not a real place', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: await clientWith(fixtureRaw),
          onSessionExpired: () {},
          // A position that never arrives leaves the placeholder centre.
          positionStream: () => const Stream<PositionFix>.empty(),
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();

    final options = tester.widget<FlutterMap>(find.byType(FlutterMap)).options;
    expect(options.initialCenter, const LatLng(0, 0));
  });

  testWidgets('the map base layer can be replaced in tests', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: await clientWith(fixtureRaw),
          onSessionExpired: () {},
          positionStream: () => const Stream<PositionFix>.empty(),
          mapLayer: const SizedBox(key: ValueKey('test-map-layer')),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byKey(const ValueKey('test-map-layer')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows a pin for each fixture cache', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-GC8MQR7J')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-GC7T4PZ')), findsOneWidget);
  });

  testWidgets('a pin keeps its pixels while the map moves', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final pin = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('pin-raster-GC9XKQ1')),
    );
    expect(pin.debugNeedsPaint, isFalse);

    await tester.drag(find.byType(FlutterMap), const Offset(-60, 0));
    await tester.pump();

    expect(pin.debugNeedsPaint, isFalse);
    await unmount(tester);
  });

  testWidgets('each pin carries the glyph of its cache type', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    const expected = {
      'GC9XKQ1': PhosphorIconsFill.cube,
      'GC8MQR7J': PhosphorIconsFill.question,
      'GC7T4PZ': PhosphorIconsFill.chatTeardrop,
    };
    for (final MapEntry(key: code, value: icon) in expected.entries) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('pin-$code')),
          matching: find.byIcon(icon),
        ),
        findsOneWidget,
        reason: 'pin $code should show $icon',
      );
    }
  });

  testWidgets('pins carry the found and DNF status badges', (tester) async {
    final data = jsonDecode(fixtureRaw) as Map<String, dynamic>;
    final results = data['results'] as List<dynamic>;
    final found = results.first as Map<String, dynamic>;
    found['userFound'] = true;
    final dnf = results[1] as Map<String, dynamic>;
    dnf['userDidNotFind'] = true;

    await pumpScreen(
      tester,
      client: await clientWith(jsonEncode(data)),
      onSessionExpired: () {},
    );

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pin-GC9XKQ1')),
        matching: find.byIcon(PhosphorIconsFill.smiley),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pin-GC8MQR7J')),
        matching: find.byIcon(PhosphorIconsFill.smileySad),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pin-GC7T4PZ')),
        matching: find.byIcon(PhosphorIconsFill.smiley),
      ),
      findsNothing,
    );
  });

  testWidgets('a pin is a 34 by 38dp shape in a 48dp tip-anchored tap box', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    Marker markerFor(String code) =>
        clusterMarkersOf(tester)
            .firstWhere((marker) => marker.child.key == ValueKey('pin-$code'));

    expect(markerFor('GC9XKQ1').width, 48);
    expect(markerFor('GC9XKQ1').height, 48);
    expect(markerFor('GC9XKQ1').alignment, Alignment.topCenter);
    expect(
      tester.getSize(
        find.descendant(
          of: find.byKey(const ValueKey('pin-GC9XKQ1')),
          matching: find.byType(CachePin),
        ),
      ),
      const Size(34, 38),
    );

    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // The selected pin moves to its own layer above the clusters; its shape
    // stays the same size, the red ring marks it.
    final selected = tester
        .widget<MarkerLayer>(find.byKey(const ValueKey('selected-pin-layer')))
        .markers
        .single;
    expect(selected.width, 48);
    expect(selected.height, 48);
    expect(
      tester.getSize(
        find.descendant(
          of: find.byKey(const ValueKey('pin-selected-GC9XKQ1')),
          matching: find.byType(CachePin),
        ),
      ),
      const Size(34, 38),
    );
  });

  testWidgets('the whole pin box is tappable, not only the glyph', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    final pin = tester.getRect(find.byKey(const ValueKey('pin-GC9XKQ1')));
    // A corner of the box, outside the circle and the glyph.
    await tester.tapAt(pin.topLeft + const Offset(2, 2));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('Riverside Walk'), findsOneWidget);
  });

  testWidgets('the selected pin is drawn outside the cluster layer', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // The selected cache leaves the cluster list, so no bubble can hide it.
    expect(
      clusterMarkersOf(tester).map((marker) => marker.child.key),
      isNot(contains(const ValueKey('pin-GC9XKQ1'))),
    );
    expect(
      find.descendant(
        of: find.byType(MarkerLayer),
        matching: find.byKey(const ValueKey('pin-selected-GC9XKQ1')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the default zoom keeps close caches as separate pins', (
    tester,
  ) async {
    final body = jsonEncode({
      'total': 2,
      'results': [
        for (final (code, lat) in [('GCNEAR1', 51.45), ('GCNEAR2', 51.451)])
          {
            'code': code,
            'name': code,
            'geocacheType': 2,
            'postedCoordinates': {'latitude': lat, 'longitude': -2.59},
          },
      ],
    });

    await pumpScreen(
      tester,
      client: await clientWith(body),
      onSessionExpired: () {},
    );

    expect(find.byType(ClusterPin), findsNothing);
    expect(find.byKey(const ValueKey('pin-GCNEAR1')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-GCNEAR2')), findsOneWidget);

    // One step above the threshold still keeps them apart.
    await zoomTo(tester, 13);
    expect(find.byType(ClusterPin), findsNothing);
  });

  testWidgets('zoomed out, nearby caches collapse into one counted bubble', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    await zoomTo(tester, 12);

    expect(find.byType(ClusterPin), findsOneWidget);
    expect(
      find.descendant(of: find.byType(ClusterPin), matching: find.text('3')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsNothing);
  });

  testWidgets('a bubble is announced once, with its count', (tester) async {
    final semantics = tester.ensureSemantics();

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await zoomTo(tester, 12);

    expect(find.bySemanticsLabel('3 caches'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a bubble rings its most common cache type', (tester) async {
    final body = jsonEncode({
      'total': 3,
      'results': [
        for (final (code, type) in [('GCA', 8), ('GCB', 2), ('GCC', 2)])
          {
            'code': code,
            'name': code,
            'geocacheType': type,
            'postedCoordinates': {'latitude': 51.45, 'longitude': -2.59},
          },
      ],
    });

    await pumpScreen(
      tester,
      client: await clientWith(body),
      onSessionExpired: () {},
    );
    await zoomTo(tester, 12);

    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(ClusterPin),
        matching: find.byType(DecoratedBox),
      ),
    );
    final decoration = box.decoration as BoxDecoration;
    expect(
      decoration.border?.top.color,
      pinStyleFor(2).color,
      reason: 'the ring carries the type, the disc stays quiet',
    );
  });

  testWidgets('tapping a bubble zooms in until the pins separate', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await zoomTo(tester, 12);
    expect(find.byType(ClusterPin), findsOneWidget);

    await tester.tap(find.byType(ClusterPin));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(controllerOf(tester).camera.zoom, greaterThan(12));
    expect(find.byType(ClusterPin), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets('tapping a bubble closes an open card', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('Riverside Walk'), findsOneWidget);

    await zoomTo(tester, 12);
    // The card's own pin can overlap the bubble, so tap its exposed lower
    // half rather than the centre.
    final bubble = tester.getRect(find.byType(ClusterPin));
    await tester.tapAt(bubble.center + const Offset(0, 14));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Riverside Walk'), findsNothing);
  });

  testWidgets('an open card keeps its pin out of the bubble when zoomed out', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await zoomTo(tester, 12);

    expect(find.text('Riverside Walk'), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-selected-GC9XKQ1')), findsOneWidget);
    expect(
      find.descendant(of: find.byType(ClusterPin), matching: find.text('2')),
      findsOneWidget,
    );
  });

  testWidgets('empty results render the map with no error', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith('{"total": 0, "results": []}'),
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsNothing);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('a location failure survives a successful search', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      positions: () =>
          Stream.error(LocationException('Location permission denied')),
      onSessionExpired: () {},
    );
    expect(find.textContaining('permission'), findsOneWidget);

    // An unrelated search succeeds: it must not clear the location error.
    controllerOf(tester).move(const LatLng(51.45, -2.59), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('permission'), findsOneWidget);
  });

  testWidgets('retry asks for the position again and recovers', (tester) async {
    var attempts = 0;

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      positions: () {
        attempts++;
        if (attempts == 1) {
          return Stream.error(LocationException('Location permission denied'));
        }
        return Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now()));
      },
      onSessionExpired: () {},
    );
    expect(find.textContaining('permission'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(attempts, 2);
    expect(find.textContaining('permission'), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets('session expiry invokes the onSessionExpired callback', (
    tester,
  ) async {
    var expired = false;

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, searchStatus: 401),
      onSessionExpired: () => expired = true,
    );

    expect(expired, true);
  });

  testWidgets('server error shows the message inline', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, searchStatus: 500),
      onSessionExpired: () {},
    );

    expect(find.textContaining('HTTP'), findsOneWidget);
  });

  testWidgets('a failed search still centres the map on the user', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, searchStatus: 500),
      onSessionExpired: () {},
    );

    final camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(51.45, 0.001));
    expect(camera.center.longitude, closeTo(-2.59, 0.001));
  });

  testWidgets('the error card offers a retry that searches again', (
    tester,
  ) async {
    var searchStatus = 500;
    final client = await clientWithHttp(
      mockSearchClient((_) => Response(fixtureRaw, searchStatus)),
    );

    await pumpScreen(tester, client: client, onSessionExpired: () {});
    expect(find.textContaining('HTTP'), findsOneWidget);

    searchStatus = 200;
    await tester.tap(find.text('Retry'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    expect(find.textContaining('HTTP'), findsNothing);
  });

  testWidgets('tapping a pin opens the popup without a position fix', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: await clientWith(fixtureRaw),
          onSessionExpired: () {},
          // A position that never arrives: no fix, no centre.
          positionStream: () => const Stream<PositionFix>.empty(),
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();

    // Panning searches the viewport, so pins are on the map anyway.
    controllerOf(tester).move(const LatLng(51.45, -2.59), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('Riverside Walk'), findsOneWidget);
    expect(find.text('Traditional Cache'), findsOneWidget);
    expect(find.textContaining(' m'), findsOneWidget);
  });

  testWidgets('retry re-searches the viewport the user chose', (tester) async {
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient((_) => Response(fixtureRaw, 500), requests: requests),
    );

    await pumpScreen(tester, client: client, onSessionExpired: () {});
    expect(find.textContaining('HTTP'), findsOneWidget);

    // The user pans away from their position and searches that viewport.
    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Retry'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    // The camera stays where the user put it...
    final camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(52.0, 0.001));
    expect(camera.center.longitude, closeTo(-1.0, 0.001));
    // ...and the retried search covers that viewport.
    final origin = searchRequests(requests).last.url.queryParameters['origin']!;
    final parts = origin.split(',');
    expect(double.parse(parts[0]), closeTo(52.0, 0.001));
    expect(double.parse(parts[1]), closeTo(-1.0, 0.001));
  });

  testWidgets('a failed search keeps the pins already on the map', (
    tester,
  ) async {
    var searches = 0;
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient((_) {
        searches++;
        return searches == 1 ? Response(fixtureRaw, 200) : Response('', 500);
      }, requests: requests),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});

    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.textContaining('try again'), findsOneWidget);
    // Off screen pins are not built as markers, but the cache still holds
    // them for a move back.
    expect(clusterMarkersOf(tester), isEmpty);

    await zoomTo(tester, 14);

    expect(clusterMarkersOf(tester), hasLength(3));
    expect(searchRequests(requests), hasLength(2));
    await unmount(tester);
  });

  testWidgets('only pins near the view are built as markers', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    expect(clusterMarkersOf(tester), hasLength(3));

    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    expect(clusterMarkersOf(tester), isEmpty);

    await zoomTo(tester, 14);
    expect(clusterMarkersOf(tester), hasLength(3));
    await unmount(tester);
  });

  testWidgets('a repeated geocode yields one pin, not a crash', (tester) async {
    final body = jsonEncode({
      'total': 2,
      'results': [
        {
          'code': 'GCDUP',
          'name': 'Duplicated',
          'geocacheType': 2,
          'postedCoordinates': {'latitude': 51.45, 'longitude': -2.59},
        },
        {
          'code': 'GCDUP',
          'name': 'Duplicated',
          'geocacheType': 2,
          'postedCoordinates': {'latitude': 51.45, 'longitude': -2.59},
        },
      ],
    });

    await pumpScreen(
      tester,
      client: await clientWith(body),
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('pin-GCDUP')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a pin opens the popup with name, type and distance', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.text('Riverside Walk'), findsOneWidget);
    expect(find.text('Traditional Cache'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PinPopup),
        matching: find.byIcon(PhosphorIconsFill.cube),
      ),
      findsOneWidget,
    );
    final meters = Geolocator.distanceBetween(51.45, -2.59, 51.45451, -2.58791);
    expect(meters.round(), 523);
    expect(find.text('${meters.round()} m'), findsOneWidget);
  });

  testWidgets('the tapped pin is drawn as selected', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('pin-selected-GC9XKQ1')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('pin-selected-GC9XKQ1')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-selected-GC8MQR7J')), findsNothing);
  });

  /// Opens the card of the fixture's first cache.
  Future<void> openFirstPin(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
  }

  testWidgets('the card is not modal, so the map stays live', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);
    final before = controllerOf(tester).camera.center;

    // A pan above the card moves the map: the card is not a route.
    await tester.dragFrom(const Offset(400, 200), const Offset(0, -120));
    await tester.pump(const Duration(milliseconds: 400));

    final after = controllerOf(tester).camera.center;
    expect(after.latitude, isNot(closeTo(before.latitude, 1e-9)));
    expect(find.text('Riverside Walk'), findsOneWidget);
  });

  testWidgets('the close button closes the card and clears the selection', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Riverside Walk'), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-selected-GC9XKQ1')), findsNothing);
  });

  testWidgets('expanding the card shows the code and coordinates', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    await tester.drag(find.text('Riverside Walk'), const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(find.text('Type'), findsNothing);
    expect(find.text(Cache.types[2]!.description), findsNothing);

    await tester.tap(find.byKey(const ValueKey('type-help')));
    await tester.pumpAndSettle();
    expect(find.text(Cache.types[2]!.description), findsOneWidget);

    expect(find.text('Code'), findsOneWidget);
    expect(find.text('GC9XKQ1'), findsOneWidget);
    expect(find.text('Coordinates'), findsOneWidget);
    expect(find.text('51.45451, -2.58791'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.byTooltip('Expand'), findsNothing);
    expect(find.byTooltip('Collapse'), findsNothing);
  });

  testWidgets('expanding a pin card requests its cache page', (tester) async {
    final requests = <Request>[];
    final page = File('test/fixtures/cache_details_page.html')
        .readAsStringSync();
    final client = await clientWithHttp(
      mockSearchClient((request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response(page, 200);
        }
        return Response(fixtureRaw, 200);
      }, requests: requests),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    await openFirstPin(tester);

    await tester.drag(find.text('Riverside Walk'), const Offset(0, -400));
    await tester.pumpAndSettle();

    final pageRequest = requests.singleWhere(
      (request) => request.url.path.startsWith('/geocache/'),
    );
    expect(pageRequest.url.path, '/geocache/GC9XKQ1');
    expect(pageRequest.url.queryParameters['decrypt'], 'y');
    expect(find.text('MapFan'), findsOneWidget);
  });

  testWidgets('expanding the card fades the map controls out of the way', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('map-filter-fade')),
          )
          .opacity,
      1,
    );
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('map-switch-fade')),
          )
          .opacity,
      1,
    );

    await tester.drag(find.text('Riverside Walk'), const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('map-filter-fade')),
          )
          .opacity,
      0,
    );
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('map-switch-fade')),
          )
          .opacity,
      0,
    );
    expect(
      find.byKey(const ValueKey('map-filter-button')).hitTestable(),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('map-list-switch')).hitTestable(),
      findsNothing,
    );
    await unmount(tester);
  });

  testWidgets('a short stepwise swipe up expands the card over the map', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Riverside Walk')),
    );
    for (var moved = 0.0; moved < 150; moved += 10) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Code'), findsOneWidget);
    expect(find.text('Riverside Walk'), findsOneWidget);
  });

  testWidgets('dragging the card up expands it', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    await tester.drag(find.text('Riverside Walk'), const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(find.text('Code'), findsOneWidget);
  });

  testWidgets('dragging the card down past the peek closes it', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    await tester.drag(find.text('Riverside Walk'), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(find.text('Riverside Walk'), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets('tapping the map closes the card', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    // Well above the card, on empty map. The map confirms a tap only after
    // its double-tap window, so advance the clock past it.
    await tester.tapAt(const Offset(20, 100));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Riverside Walk'), findsNothing);
  });

  testWidgets('the Android back button closes the card before the screen', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Riverside Walk'), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets('tapping another pin swaps the card without closing it', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    await tester.tap(find.byKey(const ValueKey('pin-GC8MQR7J')));
    await tester.pumpAndSettle();

    expect(find.text('The Locked Box'), findsOneWidget);
    expect(find.text('Riverside Walk'), findsNothing);
    expect(find.byKey(const ValueKey('pin-selected-GC8MQR7J')), findsOneWidget);
  });

  testWidgets('a search failure while the card is open keeps Retry reachable', (
    tester,
  ) async {
    var searchStatus = 200;
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, searchStatus),
        requests: requests,
      ),
    );

    await pumpScreen(tester, client: client, onSessionExpired: () {});
    await openFirstPin(tester);

    // The live map is panned behind the card, and the search fails: the sheet
    // must not swallow the error and its Retry.
    searchStatus = 500;
    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('HTTP'), findsOneWidget);

    searchStatus = 200;
    final before = searchRequests(requests).length;
    await tester.tap(find.text('Retry'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(searchRequests(requests).length, before + 1);
    expect(find.textContaining('HTTP'), findsNothing);
  });

  testWidgets('a broken element yields no pin and no spinner', (tester) async {
    final body =
        '{"total": 2, "results": ['
        '{"code": "GCINF", "geocacheType": 1e999, '
        '"postedCoordinates": {"latitude": 1e999, "longitude": -2.59}},'
        '{"code": "GCOK", "name": "OK", "geocacheType": 2, '
        '"postedCoordinates": {"latitude": 51.45, "longitude": -2.59}}]}';

    await pumpScreen(
      tester,
      client: await clientWith(body),
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('pin-GCINF')), findsNothing);
    expect(find.byKey(const ValueKey('pin-GCOK')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a search that never answers times out into a plain error card', (
    tester,
  ) async {
    final client = await clientWithHttp(stallingClient());

    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: client,
          onSessionExpired: () {},
          positionStream: () =>
              Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();

    expect(find.textContaining('timed out'), findsOneWidget);
    expect(find.textContaining('TimeoutException'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('location services off says how to fix it', (tester) async {
    final original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = FakeGeolocator(
      positionError: const LocationServiceDisabledException(),
    );
    addTearDown(() => GeolocatorPlatform.instance = original);

    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: await clientWith(fixtureRaw),
          onSessionExpired: () {},
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Location services are off'), findsOneWidget);
    expect(find.textContaining('Something went wrong'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a denied permission shows an inline message; Retry asks again', (
    tester,
  ) async {
    final geo = FakeGeolocator(permission: LocationPermission.denied);
    final original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = geo;
    addTearDown(() => GeolocatorPlatform.instance = original);

    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: await clientWith(fixtureRaw),
          onSessionExpired: () {},
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('enable it'), findsOneWidget);
    expect(geo.requestPermissionCalls, 1);

    // The user grants the permission and retries.
    geo.permissionOnRequest = LocationPermission.whileInUse;
    geo.position = fakePosition(51.45, -2.59);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(geo.requestPermissionCalls, 2);
    expect(find.textContaining('enable it'), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets(
    'a dropped connection shows a plain sentence, not exception text',
    (tester) async {
      final client = await clientWithHttp(
        mockSearchClient(
          (_) => throw ClientException(
            'Connection closed before full header was received',
          ),
        ),
      );

      await pumpScreen(tester, client: client, onSessionExpired: () {});

      expect(find.textContaining('No connection'), findsOneWidget);
      expect(find.textContaining('ClientException'), findsNothing);
    },
  );

  testWidgets('the search is bounded by the visible viewport', (tester) async {
    final requests = <Request>[];

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );

    final searches = searchRequests(requests);
    expect(searches, isNotEmpty);
    final params = searches.last.url.queryParameters;
    expect(params['box'], isNotNull);
    expect(params['rad'], '16000');
    expect(params['origin'], isNotNull);
    expect(params.containsKey('dorigin'), isFalse);
  });

  testWidgets('a burst of camera moves makes one request', (tester) async {
    final requests = <Request>[];

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );

    final before = searchRequests(requests).length;

    // A request is already open for the first of these: the rest change the
    // view while it is in flight, so they neither send nor drop its answer.
    controllerOf(tester).move(const LatLng(52.00, -1.00), 14);
    controllerOf(tester).move(const LatLng(52.02, -1.01), 14);
    controllerOf(tester).move(const LatLng(52.03, -1.02), 14);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // One search for the whole burst, not one per camera change.
    expect(searchRequests(requests).length, before + 1);
    await unmount(tester);
  });

  testWidgets('a pinch with a wobble zooms without rotating', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);

    final fingers = await startPinch(tester, center, 50);
    const angles = [2.0, -6.0, 6.0, -6.0, 0.0];
    for (var i = 0; i < angles.length; i++) {
      await movePinch(tester, fingers, center, 50 + 8.0 * (i + 1), angles[i]);
    }
    await endPinch(tester, fingers);

    final camera = controllerOf(tester).camera;
    expect(camera.zoom, greaterThan(14));
    expect(camera.rotation, closeTo(0, 1e-9));
  });

  testWidgets('a pinch locks rotation out for the rest of the gesture', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);

    // A small pinch first: zoom wins the gesture.
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center, 50 + 7.5 * i / 5, 0);
    }

    // Twisting the same fingers afterwards must not rotate.
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center, 57.5, 25 * i / 5);
    }
    await endPinch(tester, fingers);

    final camera = controllerOf(tester).camera;
    expect(camera.zoom, greaterThan(14));
    expect(camera.rotation, closeTo(0, 1e-9));
  });

  testWidgets('a 10 px pinch zooms after the slop without a jump', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center, 50 + 1.0 * i, 0);
    }
    await endPinch(tester, fingers);

    final zoom = controllerOf(tester).camera.zoom;
    // 6 of the 10 px of span survive the 4 px slop: about 0.08 of a level,
    // not the 0.14 a jump would give.
    expect(zoom, greaterThan(14.02));
    expect(zoom, lessThan(14.1));
  });

  testWidgets('a pinch starts after four pixels of span', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);

    // 50 → 53 is 6 px of span: over the new 4 px slop and under the old 8 px
    // one. The 4 px are discarded, so the gesture only zooms on the next move.
    await movePinch(tester, fingers, center, 53, 0);
    await movePinch(tester, fingers, center, 54, 0);
    await endPinch(tester, fingers);

    expect(controllerOf(tester).camera.zoom, greaterThan(14.01));
  });

  testWidgets('two fingers pan the map', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final before = controllerOf(tester).camera.center;
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center + Offset(0, 4.0 * i), 50, 0);
    }
    await endPinch(tester, fingers);

    expect(controllerOf(tester).camera.center, isNot(before));
  });

  testWidgets('a two-finger pan searches when both fingers lift', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    // Far enough to leave the ground the first search covered.
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center + Offset(0, 300.0 * i), 50, 0);
    }
    // The camera is mid-move: the gesture has not ended.
    expect(searchRequests(requests).length, before);

    await endPinch(tester, fingers);
    await tester.pump();
    expect(searchRequests(requests).length, before + 1);
    await unmount(tester);
  });

  testWidgets('a fast two-finger pan does not rotate or slide', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final grabbed = controllerOf(tester).camera.screenOffsetToLatLng(center);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center + Offset(0, 10.0 * i), 50, 0);
    }
    await endPinch(tester, fingers);

    final camera = controllerOf(tester).camera;
    expect(camera.rotation, 0);
    final screen = camera.latLngToScreenOffset(grabbed);
    expect(screen.dx, closeTo(center.dx, 1));
    expect(screen.dy, closeTo(center.dy + 40, 1));
  });

  testWidgets('a pan whose fingers move one at a time does not rotate', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      final moved = center + Offset(0, 10.0 * i);
      await fingers.first.moveTo(polar(moved, 50, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controllerOf(tester).camera.rotation, 0);
      await fingers.second.moveTo(polar(moved, 50, 180));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controllerOf(tester).camera.rotation, 0);
    }
    await endPinch(tester, fingers);
  });

  testWidgets('a fast twist rotates', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final grabbed = controllerOf(tester).camera.screenOffsetToLatLng(center);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center, 50, 5.0 * i);
    }
    await endPinch(tester, fingers);

    final camera = controllerOf(tester).camera;
    expect(camera.rotation, closeTo(20, 1));
    final screen = camera.latLngToScreenOffset(grabbed);
    expect(screen.dx, closeTo(center.dx, 1));
    expect(screen.dy, closeTo(center.dy, 1));
  });

  testWidgets('a twist with one planted finger rotates', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await fingers.second.moveTo(polar(center, 50, 180 + 3.0 * i));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await endPinch(tester, fingers);

    expect(controllerOf(tester).camera.rotation.abs(), greaterThan(0));
  });

  testWidgets('a twist with an accidental zoom still rotates', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center, 48, 2.0 * i);
    }
    await endPinch(tester, fingers);

    expect(controllerOf(tester).camera.rotation.abs(), greaterThan(0));
  });

  testWidgets('rotation starts without a jump after a pan', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);

    // A pan first: it starts at the slop and does not turn the line.
    await movePinch(tester, fingers, center + const Offset(0, 12), 50, 0);

    var last = controllerOf(tester).camera.rotation;
    for (var i = 1; i <= 5; i++) {
      await movePinch(
        tester,
        fingers,
        center + const Offset(0, 12),
        50,
        2.0 * i,
      );
      final rotation = controllerOf(tester).camera.rotation;
      expect((rotation - last).abs(), lessThan(3));
      last = rotation;
    }
    await endPinch(tester, fingers);
  });

  testWidgets('zoom starts without a jump after a twist', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center, 50, 2.0 * i);
    }

    var last = controllerOf(tester).camera.zoom;
    for (var i = 1; i <= 6; i++) {
      await movePinch(tester, fingers, center, 50 + 1.0 * i, 10);
      final zoom = controllerOf(tester).camera.zoom;
      expect((zoom - last).abs(), lessThan(0.05));
      last = zoom;
    }
    await endPinch(tester, fingers);
  });

  testWidgets(
    'a deliberate twist rotates, and the same gesture can still zoom',
    (tester) async {
      await pumpScreen(
        tester,
        client: await clientWith(fixtureRaw),
        onSessionExpired: () {},
      );
      final center = const Offset(600, 450);
      final grabbed = controllerOf(tester).camera.screenOffsetToLatLng(center);
      final fingers = await startPinch(tester, center, 50);

      // A twist must rotate.
      for (var i = 1; i <= 5; i++) {
        await movePinch(tester, fingers, center, 50, 10 * i / 5);
      }

      // The same gesture still zooms once rotating.
      for (var i = 1; i <= 5; i++) {
        await movePinch(tester, fingers, center, 50 + 15 * i / 5, 10);
      }
      await endPinch(tester, fingers);

      final camera = controllerOf(tester).camera;
      expect(camera.rotation.abs(), greaterThan(0));
      expect(camera.zoom, greaterThan(14));
      final screen = camera.latLngToScreenOffset(grabbed);
      expect(screen.dx, closeTo(center.dx, 2));
      expect(screen.dy, closeTo(center.dy, 2));
    },
  );

  testWidgets(
    'a pan starts after eight pixels and the rest follows the finger',
    (tester) async {
      await pumpScreen(
        tester,
        client: await clientWith(fixtureRaw),
        onSessionExpired: () {},
      );
      final map = controllerOf(tester);
      final start = tester.getCenter(find.byType(FlutterMap));
      // A map point 100 px below the touch: it must move with the finger.
      final grabbed = map.camera.screenOffsetToLatLng(
        start + const Offset(0, 100),
      );

      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump();
      // 10 px of finger, 8 px of slop: the point moved 2 px.
      expect(
        map.camera.latLngToScreenOffset(grabbed).dy,
        closeTo(start.dy + 100 - 2, 1.5),
      );

      await gesture.moveBy(const Offset(0, -50));
      await tester.pump();
      // The next 50 px are applied whole: 52 px in total.
      expect(
        map.camera.latLngToScreenOffset(grabbed).dy,
        closeTo(start.dy + 100 - 52, 1.5),
      );
    },
  );

  testWidgets('a pan inside the slop leaves the map still', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final map = controllerOf(tester);
    final before = map.camera.center;
    final start = tester.getCenter(find.byType(FlutterMap));

    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(0, -6));
    await tester.pump();

    expect(map.camera.center, before);
  });

  testWidgets('a pan that starts on a pin moves the map, not the card', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final before = controllerOf(tester).camera.center;
    final pin = tester.getCenter(find.byKey(const ValueKey('pin-GC9XKQ1')));

    final gesture = await tester.startGesture(pin);
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controllerOf(tester).camera.center, isNot(before));
    expect(find.text('Riverside Walk'), findsNothing);
  });

  testWidgets('a pan that rests before the lift searches at the lift', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;
    final start = tester.getCenter(find.byType(FlutterMap));

    // Far enough to leave the ground the first search covered, and fast
    // enough (300 px per 16 ms) to fling if the rest did not stop it.
    final gesture = await tester.startGesture(start);
    for (var i = 1; i <= 5; i++) {
      await gesture.moveBy(
        const Offset(-300, 0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The finger rests: the lift has no velocity, so there is no glide.
    await tester.pump(const Duration(milliseconds: 600));
    expect(searchRequests(requests).length, before);

    await gesture.up();
    await tester.pump();
    expect(searchRequests(requests).length, before);
    await tester.pump(const Duration(milliseconds: 200));
    expect(searchRequests(requests).length, before + 1);
    await unmount(tester);
  });

  testWidgets('lifting one finger of a pinch keeps panning from that finger', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final map = controllerOf(tester);
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 60);
    await movePinch(tester, fingers, center, 70, 0); // zoom wins the gesture

    await fingers.second.up();
    await tester.pump();
    final before = map.camera.center;
    await fingers.first.moveBy(const Offset(0, -40));
    await tester.pump();

    expect(map.camera.center, isNot(before));
    await fingers.first.up();
  });

  testWidgets('a pan on a rotated map follows the finger', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final map = controllerOf(tester);
    map.rotate(30);
    await tester.pump();
    final start = const Offset(400, 300);
    final grabbed = map.camera.screenOffsetToLatLng(
      start + const Offset(0, 100),
    );

    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();

    // The point stays under the finger: it moves 52 px up the screen.
    final screen = map.camera.latLngToScreenOffset(grabbed);
    expect(screen.dx, closeTo(start.dx, 2));
    expect(screen.dy, closeTo(start.dy + 100 - 52, 2));
  });

  testWidgets('touching the map during a fling stops the glide', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final map = controllerOf(tester);
    await tester.fling(find.byType(FlutterMap), const Offset(-300, 0), 2000);
    await tester.pump(const Duration(milliseconds: 100));

    final hold = await tester.startGesture(const Offset(400, 300));
    await tester.pump();
    final stopped = map.camera.center;
    // A live glide would keep moving over these 200 ms.
    await tester.pump(const Duration(milliseconds: 200));
    expect(map.camera.center, stopped);
    await hold.up();
    // Past the double-tap window, so no timer outlives the tree.
    await tester.pump(const Duration(milliseconds: 400));
    await unmount(tester);
  });

  testWidgets('a map fling glides further than Flutter stock', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final map = controllerOf(tester);
    final watched = map.camera.screenOffsetToLatLng(const Offset(400, 300));

    // 48 px per 16 ms is a 3000 px/s flick: stock travels ~1309 px, the
    // app curve ~1764 px.
    final gesture = await tester.startGesture(const Offset(400, 300));
    for (var i = 1; i <= 5; i++) {
      await gesture.moveBy(
        const Offset(-48, 0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up(timeStamp: const Duration(milliseconds: 96));
    final atLift = map.camera.latLngToScreenOffset(watched);
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final atRest = map.camera.latLngToScreenOffset(watched);

    expect((atRest.dx - atLift.dx).abs(), greaterThan(1500));
    await unmount(tester);
  });

  testWidgets('the map can be disposed during a glide', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    await tester.fling(find.byType(FlutterMap), const Offset(-1600, 0), 4000);
    await tester.pump(const Duration(milliseconds: 50));
    // The ticker is live: tearing the map down must stop it first.
    await unmount(tester);
  });

  testWidgets('a double-tap hold drag pans instead of zooming', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final map = controllerOf(tester);
    final at = const Offset(400, 300);

    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 200));
    final before = map.camera.center;

    // The second touch lands inside the double-tap window and drags.
    final gesture = await tester.startGesture(at);
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(map.camera.zoom, 14);
    expect(map.camera.center, isNot(before));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    await unmount(tester);
  });

  testWidgets('a ten-pixel drag on a pin moves the map and opens nothing', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final before = controllerOf(tester).camera.center;
    final pin = tester.getCenter(find.byKey(const ValueKey('pin-GC9XKQ1')));

    final gesture = await tester.startGesture(pin);
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controllerOf(tester).camera.center, isNot(before));
    expect(find.text('Riverside Walk'), findsNothing);
  });

  testWidgets('a short flick from a pin moves the map and opens nothing', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final pin = tester.getCenter(find.byKey(const ValueKey('pin-GC9XKQ1')));

    // 2 px every 16 ms is 125 px/s: over the fling threshold, under the pin's
    // 18 px tap slop.
    final gesture = await tester.startGesture(pin);
    for (var i = 1; i <= 8; i++) {
      await gesture.moveBy(
        const Offset(0, -2),
        timeStamp: Duration(milliseconds: 16 * i),
      );
    }
    await gesture.up(timeStamp: const Duration(milliseconds: 144));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Riverside Walk'), findsNothing);
  });

  testWidgets('a hand-off pan searches after the settle delay', (tester) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 60);
    // Neither span nor centroid moves: the pinch never starts.
    await fingers.second.up();
    await tester.pump();

    for (var i = 1; i <= 5; i++) {
      await fingers.first.moveBy(
        const Offset(-300, 0),
        timeStamp: Duration(milliseconds: 200 * i),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(searchRequests(requests).length, before);

    await fingers.first.up();
    await tester.pump();
    expect(searchRequests(requests).length, before);
    await tester.pump(const Duration(milliseconds: 199));
    expect(searchRequests(requests).length, before);
    await tester.pump(const Duration(milliseconds: 1));
    expect(searchRequests(requests).length, before + 1);
    await unmount(tester);
  });

  testWidgets('a cancelled gesture does not glide', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final map = controllerOf(tester);
    final gesture = await tester.startGesture(const Offset(400, 300));
    for (var i = 1; i <= 5; i++) {
      await gesture.moveBy(
        const Offset(0, -40),
        timeStamp: Duration(milliseconds: 16 * i),
      );
    }
    await gesture.cancel();
    await tester.pump();
    final stopped = map.camera.center;

    // A glide would move the camera over these 200 ms.
    await tester.pump(const Duration(milliseconds: 200));
    expect(map.camera.center, stopped);
    await unmount(tester);
  });

  testWidgets('the compass sits at the bottom right above locate', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    controllerOf(tester).move(const LatLng(51.40, -2.40), 14);
    await tester.pump(const Duration(milliseconds: 50));

    final screen = tester.getSize(find.byType(Scaffold));
    final compass = tester.getRect(find.byKey(const ValueKey('map-compass')));
    final locate = tester.getRect(find.byKey(const ValueKey('map-locate')));
    expect(compass.right, closeTo(screen.width - 12, 1));
    expect(compass.bottom, closeTo(locate.top - 8, 1));
    expect(locate.right, closeTo(screen.width - 12, 1));
    expect(locate.bottom, closeTo(screen.height - 12, 1));
    // Nothing to reset at launch: the compass is away.
    expect(
      tester
          .widget<Opacity>(find.byKey(const ValueKey('compass-opacity')))
          .opacity,
      0,
    );
    await unmount(tester);
  });

  testWidgets('a twist is reset to north from the compass', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final center = const Offset(600, 450);
    final fingers = await startPinch(tester, center, 50);
    for (var i = 1; i <= 5; i++) {
      await movePinch(tester, fingers, center, 50, 5.0 * i);
    }
    await endPinch(tester, fingers);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));
    expect(controllerOf(tester).camera.rotation.abs(), greaterThan(10));
    expect(
      tester
          .widget<Opacity>(find.byKey(const ValueKey('compass-opacity')))
          .opacity,
      1,
    );

    await tester.tap(find.byKey(const ValueKey('map-compass')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controllerOf(tester).camera.rotation % 360, closeTo(0, 1e-9));
  });

  testWidgets('a search asks for three times the visible viewport', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );

    final bounds = controllerOf(tester).camera.visibleBounds;
    // `.last`: the first camera settle can schedule one extra search for the
    // same box, which the cache then answers.
    final box = searchRequests(requests).last.url.queryParameters['box']!
        .split(',')
        .map(double.parse)
        .toList();
    expect(box[0], closeTo(2 * bounds.north - bounds.south, 1e-6));
    expect(box[1], closeTo(2 * bounds.west - bounds.east, 1e-6));
    expect(box[2], closeTo(2 * bounds.south - bounds.north, 1e-6));
    expect(box[3], closeTo(2 * bounds.east - bounds.west, 1e-6));
  });

  testWidgets('panning back into a searched area reuses the pins', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    expect(searchRequests(requests).length, before + 1);

    controllerOf(tester).move(const LatLng(51.45, -2.59), 14);
    await tester.pump();
    expect(searchRequests(requests).length, before + 1);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(searchRequests(requests).length, before + 1);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets('a settled pan into new ground waits 200 ms before searching', (
    tester,
  ) async {
    final requests = <Request>[];
    final pan = Completer<Response>();
    var searches = 0;
    final client = await clientWithHttp(
      mockSearchClient((_) {
        searches++;
        return searches == 1 ? Response(fixtureRaw, 200) : pan.future;
      }, requests: requests),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    final before = searchRequests(requests).length;

    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump();

    expect(searchRequests(requests).length, before);
    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);

    await tester.pump(const Duration(milliseconds: 199));
    expect(searchRequests(requests).length, before);

    await tester.pump(const Duration(milliseconds: 1));
    expect(searchRequests(requests).length, before + 1);
    expect(find.byKey(const ValueKey('loading-pill')), findsOneWidget);

    pan.complete(Response(fixtureRaw, 200));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    await unmount(tester);
  });

  testWidgets('a new movement cancels the pending pin search', (tester) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(searchRequests(requests).length, before);

    controllerOf(tester).move(const LatLng(53.0, -1.0), 14);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 199));
    expect(searchRequests(requests).length, before);

    await tester.pump(const Duration(milliseconds: 1));
    expect(searchRequests(requests).length, before + 1);
    expect(
      searchRequests(requests).last.url.queryParameters['origin'],
      '53.0,-1.0',
    );
    await unmount(tester);
  });

  testWidgets('pins stay visible while panning and waiting to search', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    final gesture = await tester.startGesture(const Offset(400, 300));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump();
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    expect(searchRequests(requests).length, before);
    await unmount(tester);
  });

  testWidgets('unmounting during the settle wait cancels the pin search', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump();
    await unmount(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(searchRequests(requests).length, before);
  });

  testWidgets('a capped answer does not hide the next pan', (tester) async {
    // The site answers with the nearest caches only, so the pins stop well
    // short of the edge of the 3x box the map asked for.
    const cappedBody = '''
{"total":5000,"results":[{"code":"GCB","name":"B","geocacheType":2,
"postedCoordinates":{"latitude":51.455,"longitude":-2.59}}]}
''';
    final requests = <Request>[];
    final pending = Completer<Response>();
    var hold = false;
    final client = await clientWithHttp(
      mockSearchClient((_) {
        return hold ? pending.future : Response(cappedBody, 200);
      }, requests: requests),
    );
    await pumpScreen(
      tester,
      client: client,
      initialView: (lat: 51.45, lon: -2.59),
      onSessionExpired: () {},
    );
    expect(find.byKey(const ValueKey('pin-GCB')), findsOneWidget);
    hold = true;
    final before = searchRequests(requests).length;

    // Still inside the 3x box, past the view the answer was asked for.
    controllerOf(tester).move(const LatLng(51.465, -2.59), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(searchRequests(requests).length, before + 1);
    expect(find.byKey(const ValueKey('pin-GCB')), findsOneWidget);
    expect(find.byKey(const ValueKey('loading-pill')), findsOneWidget);
    pending.complete(Response(fixtureRaw, 200));
    await settleResponse(tester);
    await unmount(tester);
  });

  testWidgets('clusters show caches from every loaded area after zooming out', (
    tester,
  ) async {
    var searches = 0;
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient((_) {
        searches++;
        return searches == 1
            ? Response(fixtureRaw, 200)
            : searchResponse([jsonPin('GCB', 52, -1)]);
      }, requests: requests),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});

    await moveMap(tester, const LatLng(52.0, -1.0));
    expect(find.byKey(const ValueKey('pin-GCB')), findsOneWidget);

    final before = searchRequests(requests).length;
    await moveMap(tester, const LatLng(51.45, -2.59), zoom: 12);

    final keys = clusterMarkersOf(tester).map((marker) => marker.child.key);
    expect(keys, contains(const ValueKey('pin-GC9XKQ1')));
    expect(keys, contains(const ValueKey('pin-GCB')));
    expect(searchRequests(requests).length, before);
    await unmount(tester);
  });

  testWidgets('List shows caches retained from an earlier area', (
    tester,
  ) async {
    var searches = 0;
    final client = await clientWithHttp(
      mockSearchClient((_) {
        searches++;
        return searches == 1
            ? Response(fixtureRaw, 200)
            : searchResponse([jsonPin('GCB', 52, -1)]);
      }),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});

    await moveMap(tester, const LatLng(52.0, -1.0));

    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();

    expect(listCodes(tester), containsAll(['GC9XKQ1', 'GCB']));
    await unmount(tester);
  });

  testWidgets('a partial cached view shows its pins while the rest loads', (
    tester,
  ) async {
    final requests = <Request>[];
    final pending = Completer<Response>();
    final client = await clientWithHttp(
      mockSearchClient((_) => pending.future, requests: requests),
    );
    final store = cachedStore(
      [mapCache('GCSIDE', lon: -2.60)],
      box: const SearchBox(
        maxLat: 51.6,
        minLon: -2.7,
        minLat: 51.3,
        maxLon: -2.59,
      ),
    );

    await pumpScreen(
      tester,
      client: client,
      cacheStore: store,
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('pin-GCSIDE')), findsOneWidget);
    expect(find.byKey(const ValueKey('loading-pill')), findsOneWidget);
    final searches = searchRequests(requests);
    expect(searches, hasLength(1));
    final origin = searches.last.url.queryParameters['origin']!
        .split(',')
        .map(double.parse)
        .toList();
    expect(origin[1], greaterThan(-2.59));

    pending.complete(searchResponse([jsonPin('GCNEW', 51.45, -2.58)]));
    await settleResponse(tester);

    expect(find.byKey(const ValueKey('pin-GCSIDE')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-GCNEW')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets(
    'a fully covered stale view shows pins with no Loading while it refreshes',
    (tester) async {
      final requests = <Request>[];
      final pending = Completer<Response>();
      final client = await clientWithHttp(
        mockSearchClient((_) => pending.future, requests: requests),
      );
      final store = cachedStore([mapCache('GCOLD')], stale: true);

      await pumpScreen(
        tester,
        client: client,
        cacheStore: store,
        onSessionExpired: () {},
      );

      expect(find.byKey(const ValueKey('pin-GCOLD')), findsOneWidget);
      expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
      expect(searchRequests(requests), isNotEmpty);

      pending.complete(searchResponse([jsonPin('GCNEW', 51.45, -2.59)]));
      await settleResponse(tester);

      expect(find.byKey(const ValueKey('pin-GCOLD')), findsOneWidget);
      expect(find.byKey(const ValueKey('pin-GCNEW')), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets('a failed quiet refresh leaves cached pins and no error card', (
    tester,
  ) async {
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient((_) => Response('', 500), requests: requests),
    );
    final store = cachedStore([mapCache('GCOLD')], stale: true);

    await pumpScreen(
      tester,
      client: client,
      cacheStore: store,
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('pin-GCOLD')), findsOneWidget);
    expect(find.textContaining('try again'), findsNothing);
    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    expect(searchRequests(requests), isNotEmpty);
    await unmount(tester);
  });

  testWidgets('a zoomed out clustered view sends no search until zoomed in', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    // Clusters are drawn at zoom 12 and below: scrolling across the world
    // there spends no request.
    await zoomTo(tester, 12);
    expect(clusterMarkersOf(tester), hasLength(3));
    Future<void> move(double zoom) async {
      controllerOf(tester).move(const LatLng(40.7128, -74.0060), zoom);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));
    }

    await move(8);

    expect(searchRequests(requests).length, before);
    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    expect(clusterMarkersOf(tester), hasLength(3));

    // Zooming in past the cluster threshold asks for the new view.
    await move(13);

    expect(searchRequests(requests).length, before + 1);
    await unmount(tester);
  });

  testWidgets('zooming out before the first pins land stops the pill', (
    tester,
  ) async {
    final requests = <Request>[];
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
      positions: () => positions.stream,
    );
    expect(find.byKey(const ValueKey('loading-pill')), findsOneWidget);
    final before = searchRequests(requests).length;

    controllerOf(tester).move(const LatLng(51.45, -2.59), 8);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    expect(searchRequests(requests).length, before);

    // The first fix keeps the clustered zoom and still sends nothing.
    positions.add((lat: 51.5, lon: -2.6, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(searchRequests(requests).length, before);
    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    await unmount(tester);
  });

  testWidgets('a pan inside the searched ground sends nothing', (tester) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    // Still inside the 3x box around the first view.
    controllerOf(tester).move(const LatLng(51.47, -2.60), 14);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(searchRequests(requests).length, before);
    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    await unmount(tester);
  });

  testWidgets('no search while a finger stays down', (tester) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    // Far enough to leave the ground the first search covered.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(FlutterMap)),
    );
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(-400, -400));
    }
    await tester.pump();
    // The map is mid-move: the user is still deciding where to stop.
    expect(searchRequests(requests).length, before);

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(searchRequests(requests).length, before + 1);
    await unmount(tester);
  });

  testWidgets('a fling searches when the glide ends, not at the lift', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final before = searchRequests(requests).length;

    await tester.fling(find.byType(FlutterMap), const Offset(-1600, 0), 4000);
    await tester.pump();
    expect(searchRequests(requests).length, before);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 200));
    expect(searchRequests(requests).length, before + 1);
    await unmount(tester);
  });

  testWidgets('a rate limit on the first load stops the loading pill', (
    tester,
  ) async {
    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, 429, headers: {'retry-after': '30'}),
      ),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});

    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    await unmount(tester);
  });

  testWidgets('a fresh empty answer stops the loading pill', (tester) async {
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient((_) => Response(fixtureRaw, 200), requests: requests),
    );
    final store = cachedStore(const []);
    await pumpScreen(
      tester,
      client: client,
      cacheStore: store,
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    expect(searchRequests(requests), isEmpty);
    await unmount(tester);
  });

  testWidgets('a rate limit shows a warning chip, not an error card', (
    tester,
  ) async {
    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, 429, headers: {'retry-after': '30'}),
      ),
    );

    await pumpScreen(tester, client: client, onSessionExpired: () {});

    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);
    expect(find.text('Rate limited'), findsOneWidget);
    expect(find.textContaining('HTTP'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the rate-limit warning fades out after five seconds', (
    tester,
  ) async {
    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, 429, headers: {'retry-after': '30'}),
      ),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});

    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    // The banner fades for 150 ms before it leaves the tree.
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('rate-limit-banner')), findsNothing);
    expect(find.text('Rate limited'), findsNothing);
    await unmount(tester);
  });

  testWidgets('tapping the warning explains the limit', (tester) async {
    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, 429, headers: {'retry-after': '30'}),
      ),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});

    await tester.tap(find.byKey(const ValueKey('rate-limit-banner')));
    await tester.pumpAndSettle();

    expect(find.text('Slow down'), findsOneWidget);
    expect(
      find.textContaining('Geocaching.com is refusing searches'),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('no search is sent while the cool-down runs', (tester) async {
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, 429, headers: {'retry-after': '30'}),
        requests: requests,
      ),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    final before = searchRequests(requests).length;

    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 2));

    expect(searchRequests(requests).length, before);
    await unmount(tester);
  });

  testWidgets('one quiet retry runs when the cool-down ends', (tester) async {
    var searches = 0;
    final client = await clientWithHttp(
      mockSearchClient((_) {
        searches++;
        return searches == 1
            ? Response(fixtureRaw, 429, headers: {'retry-after': '5'})
            : Response(fixtureRaw, 200);
      }),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));

    expect(searches, 2);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets('a second rate limit leaves a card the user can close', (
    tester,
  ) async {
    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, 429, headers: {'retry-after': '5'}),
      ),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('still refusing'), findsOneWidget);
    expect(find.byKey(const ValueKey('rate-limit-banner')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('dismiss-search-error')));
    await tester.pump();

    expect(find.textContaining('still refusing'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('a rate limit leaves the pins already on the map', (
    tester,
  ) async {
    var searches = 0;
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient((_) {
        searches++;
        return searches == 1
            ? Response(fixtureRaw, 200)
            : Response(fixtureRaw, 429, headers: {'retry-after': '30'});
      }, requests: requests),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    await tester.pump();
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);

    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);
    expect(clusterMarkersOf(tester), isEmpty);

    // The cached ground still answers while the cool-down holds the network.
    await zoomTo(tester, 14);

    expect(clusterMarkersOf(tester), hasLength(3));
    expect(searchRequests(requests), hasLength(2));
    await unmount(tester);
  });

  testWidgets(
    'a late answer is kept and the current view still loads its own pins',
    (tester) async {
      const otherBody = '''
{"total":1,"results":[{"code":"GCB","name":"B","geocacheType":2,
"postedCoordinates":{"latitude":55.0,"longitude":-3.0}}]}
''';
      final slow = Completer<Response>();
      final next = Completer<Response>();
      final requests = <Request>[];
      var searches = 0;
      final client = await clientWithHttp(
        mockSearchClient((_) {
          searches++;
          return switch (searches) {
            1 => Response(fixtureRaw, 200),
            2 => slow.future,
            _ => next.future,
          };
        }, requests: requests),
      );
      await pumpScreen(tester, client: client, onSessionExpired: () {});

      controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      // While that request is open, the user pans far away.
      controllerOf(tester).move(const LatLng(55.0, -3.0), 14);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      slow.complete(Response(otherBody, 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      // The late pin is kept, and the current view still asks for its missing
      // ground.
      expect(find.byKey(const ValueKey('pin-GCB')), findsOneWidget);
      expect(searchRequests(requests), hasLength(3));

      next.complete(Response(fixtureRaw, 200));
      await tester.pump();
      await tester.pump();
      await unmount(tester);
    },
  );

  testWidgets('a later rate limit shows the warning again', (tester) async {
    var searches = 0;
    final client = await clientWithHttp(
      mockSearchClient((_) {
        searches++;
        return searches == 2
            ? Response(fixtureRaw, 200)
            : Response(fixtureRaw, 429, headers: {'retry-after': '30'});
      }),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('rate-limit-banner')), findsNothing);

    // The quiet retry succeeds, ending the episode.
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);

    // A later 429 starts a new episode, with a fresh warning.
    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('cached ground still renders during the cool-down', (
    tester,
  ) async {
    const otherBody = '''
{"total":1,"results":[{"code":"GCB","name":"B","geocacheType":2,
"postedCoordinates":{"latitude":52.0,"longitude":-1.0}}]}
''';
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient((request) {
        final origin = request.url.queryParameters['origin'] ?? '';
        if (origin.startsWith('53.0')) {
          return Response(fixtureRaw, 429, headers: {'retry-after': '30'});
        }
        if (origin.startsWith('52.0')) return Response(otherBody, 200);
        return Response(fixtureRaw, 200);
      }, requests: requests),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});

    // The first viewport is cached.
    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byKey(const ValueKey('pin-GCB')), findsOneWidget);

    // A 429 elsewhere starts the cool-down.
    controllerOf(tester).move(const LatLng(53.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);
    final before = searchRequests(requests).length;

    // Panning back into the first area is answered from the cache.
    controllerOf(tester).move(const LatLng(51.45, -2.59), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(searchRequests(requests).length, before);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Retry on the rate-limit card searches again', (tester) async {
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, 429, headers: {'retry-after': '5'}),
        requests: requests,
      ),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('still refusing'), findsOneWidget);

    final before = searchRequests(requests).length;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(searchRequests(requests).length, before + 1);
    await unmount(tester);
  });

  testWidgets('Retry asks for the position again during a cool-down', (
    tester,
  ) async {
    final geo = FakeGeolocator(permission: LocationPermission.denied);
    final original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = geo;
    addTearDown(() => GeolocatorPlatform.instance = original);

    final client = await clientWithHttp(
      mockSearchClient(
        (_) => Response(fixtureRaw, 429, headers: {'retry-after': '30'}),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: client,
          onSessionExpired: () {},
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('enable it'), findsOneWidget);

    // With no fix the map still searches when panned, and the 429 starts a
    // cool-down.
    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byKey(const ValueKey('rate-limit-banner')), findsOneWidget);

    final calls = geo.requestPermissionCalls;
    await tester.tap(find.text('Retry'));
    await tester.pump();

    expect(geo.requestPermissionCalls, calls + 1);
    await unmount(tester);
  });

  testWidgets('opens at the stored view before a fix arrives', (tester) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      // A fix that never arrives must not replace the stored view.
      positions: () => const Stream<PositionFix>.empty(),
      onSessionExpired: () {},
      initialView: (lat: 48.86, lon: 2.35),
    );

    final options = tester.widget<FlutterMap>(find.byType(FlutterMap)).options;
    expect(options.initialCenter, const LatLng(48.86, 2.35));
    expect(controllerOf(tester).camera.zoom, 14);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(searchRequests(requests), hasLength(1));
    expect(
      searchRequests(requests).single.url.queryParameters['origin'],
      '48.86,2.35',
    );
    await unmount(tester);
  });

  testWidgets('the stored view waits for its tiles before loading caches', (
    tester,
  ) async {
    final requests = <Request>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: await clientWith(fixtureRaw, requests: requests),
          onSessionExpired: () {},
          positionStream: () => const Stream<PositionFix>.empty(),
          mapLayer: const SizedBox.shrink(),
          initialView: (lat: 48.86, lon: 2.35),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));
    expect(searchRequests(requests), isEmpty);

    await tester.pump(const Duration(milliseconds: 600));
    expect(searchRequests(requests), hasLength(1));
    expect(
      searchRequests(requests).single.url.queryParameters['origin'],
      '48.86,2.35',
    );
    await unmount(tester);
  });

  testWidgets('retry with a stored view retries the failed search', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(
        fixtureRaw,
        searchStatus: 500,
        requests: requests,
      ),
      positions: () =>
          Stream.error(LocationException('Location permission denied')),
      onSessionExpired: () {},
      initialView: (lat: 48.86, lon: 2.35),
    );

    expect(find.textContaining('HTTP 500'), findsOneWidget);
    expect(searchRequests(requests), hasLength(1));
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(controllerOf(tester).camera.center, const LatLng(48.86, 2.35));
    expect(searchRequests(requests), hasLength(2));
    await unmount(tester);
  });

  testWidgets('a fix while backgrounded stores the fix, not the placeholder', (
    tester,
  ) async {
    final store = FakeViewStore();
    final fix = StreamController<PositionFix>();
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      positions: () => fix.stream,
      onSessionExpired: () {},
      viewStore: store,
    );

    fix.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await Future<void>.microtask(() {});
    expect(controllerOf(tester).camera.center, const LatLng(51.45, -2.59));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(store.stored, (lat: 51.45, lon: -2.59));
    await unmount(tester);
  });

  testWidgets('the neutral placeholder is not saved as a stored view', (
    tester,
  ) async {
    final store = FakeViewStore();
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      positions: () => const Stream<PositionFix>.empty(),
      onSessionExpired: () {},
      viewStore: store,
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(store.saves, 0);
    expect(store.stored, isNull);
    await unmount(tester);
  });

  testWidgets('a pan before any fix is still saved', (tester) async {
    final store = FakeViewStore();
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      positions: () =>
          Stream.error(LocationException('Location permission denied')),
      onSessionExpired: () {},
      viewStore: store,
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(FlutterMap)),
    );
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    final panned = controllerOf(tester).camera.center;
    expect(panned, isNot(const LatLng(0, 0)));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(store.stored, (lat: panned.latitude, lon: panned.longitude));
    await unmount(tester);
  });

  testWidgets('saves the map centre when the app goes to the background', (
    tester,
  ) async {
    final store = FakeViewStore();
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      initialView: (lat: 48.86, lon: 2.35),
      viewStore: store,
    );

    // Let the launch flight to the fix finish before the user pans.
    await tester.pump(const Duration(milliseconds: 400));
    controllerOf(tester).move(const LatLng(52.37, 4.89), 14);
    await tester.pump(const Duration(milliseconds: 400));
    expect(store.saves, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(store.stored, (lat: 52.37, lon: 4.89));
    await unmount(tester);
  });

  testWidgets('the device stream yields the last known fix first', (
    tester,
  ) async {
    final cachedAt = DateTime.now().subtract(const Duration(minutes: 5));
    final original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = FakeGeolocator(
      lastPosition: fakePosition(51.45, -2.59, timestamp: cachedAt),
      position: fakePosition(51.50, -2.65),
    );
    addTearDown(() => GeolocatorPlatform.instance = original);

    final screen = MapScreen(
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      mapLayer: const SizedBox.shrink(),
    );
    final fixes = (await tester.runAsync(
      () => screen.devicePositions().take(2).toList(),
    ))!;

    expect(fixes, hasLength(2));
    expect(fixes.first.lat, 51.45);
    expect(fixes.first.lon, -2.59);
    expect(fixes.first.at, cachedAt);
    expect(
      DateTime.now().difference(fixes.first.at),
      greaterThan(const Duration(seconds: 10)),
    );
    expect(fixes.last.lat, 51.50);
  });

  testWidgets('a stale last known fix opens the map there with a grey dot', (
    tester,
  ) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
    );

    positions.add((
      lat: 51.45,
      lon: -2.59,
      at: DateTime.now().subtract(const Duration(minutes: 5)),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(51.45, 1e-4));
    expect(camera.center.longitude, closeTo(-2.59, 1e-4));
    expect(camera.zoom, 14);
    expect(userDotOf(tester).locked, isFalse);
  });

  testWidgets('a last known location replaces the stored view', (tester) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 48.86, lon: 2.35),
    );
    expect(controllerOf(tester).camera.center, const LatLng(48.86, 2.35));

    positions.add((
      lat: 51.45,
      lon: -2.59,
      at: DateTime.now().subtract(const Duration(minutes: 5)),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(51.45, 1e-4));
    expect(camera.center.longitude, closeTo(-2.59, 1e-4));
    expect(userDotOf(tester).locked, isFalse);

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    expect(userDotOf(tester).locked, isTrue);
  });

  testWidgets('fresh fixes keep following until the user pans', (tester) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
    );

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(controllerOf(tester).camera.center.latitude, closeTo(51.45, 1e-4));

    positions.add((lat: 51.46, lon: -2.60, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    expect(controllerOf(tester).camera.center.latitude, closeTo(51.46, 1e-4));

    await tester.drag(find.byType(FlutterMap), const Offset(60, 0));
    await tester.pump();
    final panned = controllerOf(tester).camera.center;
    positions.add((lat: 51.50, lon: -2.65, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controllerOf(tester).camera.center, panned);
  });

  testWidgets('the locate button resumes following', (tester) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
    );
    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.drag(find.byType(FlutterMap), const Offset(60, 0));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('map-locate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    positions.add((lat: 51.50, lon: -2.65, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(51.50, 1e-4));
    expect(camera.center.longitude, closeTo(-2.65, 1e-4));
  });

  testWidgets('opening a search result stops following', (tester) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    final focus = MapFocusController();
    addTearDown(focus.dispose);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      focus: focus,
    );
    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    focus.showPlace(lat: 48.86, lon: 2.35);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(controllerOf(tester).camera.center.latitude, closeTo(48.86, 1e-4));

    positions.add((lat: 51.50, lon: -2.65, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(controllerOf(tester).camera.center.latitude, closeTo(48.86, 1e-4));
  });

  testWidgets('following close fixes sends one cache search', (tester) async {
    final requests = <Request>[];
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
      positions: () => positions.stream,
    );

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(searchRequests(requests), hasLength(1));

    positions.add((lat: 51.4505, lon: -2.5905, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(searchRequests(requests), hasLength(1));
  });

  testWidgets('a pan before a stale fix prevents the jump', (tester) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
    );
    await tester.drag(find.byType(FlutterMap), const Offset(60, 0));
    await tester.pump();
    final panned = controllerOf(tester).camera.center;

    positions.add((
      lat: 51.45,
      lon: -2.59,
      at: DateTime.now().subtract(const Duration(minutes: 5)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controllerOf(tester).camera.center, panned);
  });

  testWidgets('the stream runs only while the map is visible', (tester) async {
    var starts = 0;
    var cancels = 0;
    final positions = StreamController<PositionFix>.broadcast(
      onCancel: () => cancels++,
    );
    addTearDown(positions.close);
    Stream<PositionFix> factory() {
      starts++;
      return positions.stream;
    }

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: factory,
      visible: true,
    );
    expect(starts, 1);

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: factory,
      visible: false,
    );
    expect(cancels, 1);

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: factory,
      visible: true,
    );
    expect(starts, 2);
  });

  testWidgets('a stream error with nowhere to sit shows the card', (
    tester,
  ) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
    );

    positions.addError(
      LocationException(
        'Location permission denied — enable it to load caches',
      ),
    );
    await tester.pump();

    expect(find.textContaining('Location permission denied'), findsOneWidget);
  });

  testWidgets('a stream error with a stored view is quiet', (tester) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 48.86, lon: 2.35),
    );

    positions.addError(
      LocationException(
        'Location permission denied — enable it to load caches',
      ),
    );
    await tester.pump();

    expect(find.textContaining('Location permission denied'), findsNothing);
    expect(controllerOf(tester).camera.center.latitude, closeTo(48.86, 1e-4));
    expect(controllerOf(tester).camera.center.longitude, closeTo(2.35, 1e-4));
  });

  testWidgets('an old dot does not hide a launch error', (tester) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
    );

    positions.add((
      lat: 51.45,
      lon: -2.59,
      at: DateTime.now().subtract(const Duration(minutes: 5)),
    ));
    await tester.pump();

    positions.addError(
      LocationException(
        'Location permission denied — enable it to load caches',
      ),
    );
    await tester.pump();

    expect(find.textContaining('Location permission denied'), findsOneWidget);
  });

  testWidgets('no location loading pill is shown while acquiring', (
    tester,
  ) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 51.45, lon: -2.59),
    );

    positions.add((
      lat: 51.45,
      lon: -2.59,
      at: DateTime.now().subtract(const Duration(minutes: 5)),
    ));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('locating-pill')), findsNothing);
    expect(userDotOf(tester).locked, isFalse);
  });

  testWidgets('a return from background greys the dot and shows no pill', (
    tester,
  ) async {
    final positions = StreamController<PositionFix>.broadcast();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 51.45, lon: -2.59),
    );

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(userDotOf(tester).locked, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.byKey(const ValueKey('locating-pill')), findsNothing);
    expect(userDotOf(tester).locked, isFalse);

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();

    expect(userDotOf(tester).locked, isTrue);
  });

  testWidgets('a stream error greys the dot and leaves no pill', (
    tester,
  ) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 51.45, lon: -2.59),
    );

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    expect(userDotOf(tester).locked, isTrue);

    positions.addError(
      LocationException(
        'Location permission denied — enable it to load caches',
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('locating-pill')), findsNothing);
    expect(userDotOf(tester).locked, isFalse);
  });

  testWidgets('the cone shows with a fresh fix and a heading', (tester) async {
    final positions = StreamController<PositionFix>();
    final headings = StreamController<double?>.broadcast();
    addTearDown(positions.close);
    addTearDown(headings.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      heading: () => headings.stream,
    );
    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    expect(userDotOf(tester).locked, isTrue);
    expect(find.byKey(const ValueKey('user-heading-cone')), findsNothing);

    headings.add(90);
    await tester.pump();
    await tester.pump();

    expect(userDotOf(tester).heading, 90);
    expect(find.byKey(const ValueKey('user-heading-cone')), findsOneWidget);
  });

  testWidgets('a grey dot hides the cone and a heading error clears it', (
    tester,
  ) async {
    final positions = StreamController<PositionFix>();
    final headings = StreamController<double?>.broadcast();
    addTearDown(positions.close);
    addTearDown(headings.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 51.45, lon: -2.59),
      heading: () => headings.stream,
    );
    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    headings.add(90);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('user-heading-cone')), findsOneWidget);

    headings.add(null);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('user-heading-cone')), findsNothing);

    headings.add(90);
    await tester.pump();
    await tester.pump();
    headings.addError(StateError('compass failed'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('user-heading-cone')), findsNothing);

    positions.add((
      lat: 51.45,
      lon: -2.59,
      at: DateTime.now().subtract(const Duration(minutes: 5)),
    ));
    await tester.pump();
    await tester.pump();
    expect(userDotOf(tester).locked, isFalse);
    expect(find.byKey(const ValueKey('user-heading-cone')), findsNothing);
  });

  testWidgets('rotating the map moves the cone with it', (tester) async {
    final positions = StreamController<PositionFix>();
    final headings = StreamController<double?>.broadcast();
    addTearDown(positions.close);
    addTearDown(headings.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      heading: () => headings.stream,
    );
    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    headings.add(90);
    await tester.pump();
    await tester.pump();

    controllerOf(tester).rotate(30);
    await tester.pump();
    await tester.pump();

    expect(userDotOf(tester).heading, 90);
    expect(userDotOf(tester).mapRotation, closeTo(30, 1e-6));
  });

  testWidgets('a heading update does not rebuild the marker layer', (
    tester,
  ) async {
    final positions = StreamController<PositionFix>();
    final headings = StreamController<double?>.broadcast();
    addTearDown(positions.close);
    addTearDown(headings.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      heading: () => headings.stream,
    );
    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    final before = tester.widget<MarkerLayer>(
      find.byKey(const ValueKey('user-dot-layer')),
    );

    headings.add(120);
    await tester.pump();
    await tester.pump();

    final after = tester.widget<MarkerLayer>(
      find.byKey(const ValueKey('user-dot-layer')),
    );
    expect(identical(before, after), isTrue);
    expect(userDotOf(tester).heading, 120);
  });

  testWidgets('the compass stops on pause and waits for a fresh fix', (
    tester,
  ) async {
    var starts = 0;
    var cancels = 0;
    final positions = StreamController<PositionFix>.broadcast();
    final headings = StreamController<double?>.broadcast(
      onListen: () => starts++,
      onCancel: () => cancels++,
    );
    addTearDown(positions.close);
    addTearDown(headings.close);
    Stream<PositionFix> positionFactory() => positions.stream;
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: positionFactory,
      heading: () => headings.stream,
    );
    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    expect(starts, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(cancels, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(starts, 1);

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    expect(starts, 2);
  });

  testWidgets('the compass stops while the map tab is hidden', (tester) async {
    var starts = 0;
    var cancels = 0;
    final positions = StreamController<PositionFix>.broadcast();
    final headings = StreamController<double?>.broadcast(
      onListen: () => starts++,
      onCancel: () => cancels++,
    );
    addTearDown(positions.close);
    addTearDown(headings.close);
    Stream<PositionFix> positionFactory() => positions.stream;
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: positionFactory,
      visible: true,
      heading: () => headings.stream,
    );
    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump();
    expect(starts, 1);
    expect(cancels, 0);

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: positionFactory,
      visible: false,
      heading: () => headings.stream,
    );
    expect(cancels, 1);
  });

  testWidgets('find-me while acquiring follows the fresh fix', (tester) async {
    final positions = StreamController<PositionFix>.broadcast();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 51.45, lon: -2.59),
    );

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    controllerOf(tester).move(const LatLng(51.40, -2.40), 10);
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const ValueKey('map-locate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    var camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(51.45, 1e-9));
    expect(camera.center.longitude, closeTo(-2.59, 1e-9));
    expect(camera.zoom, 14);

    positions.add((lat: 51.50, lon: -2.65, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(51.50, 1e-9));
    expect(camera.center.longitude, closeTo(-2.65, 1e-9));
    expect(camera.zoom, 14);
    await unmount(tester);
  });

  testWidgets('a pan cancels the pending find-me', (tester) async {
    final positions = StreamController<PositionFix>.broadcast();
    addTearDown(positions.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 51.45, lon: -2.59),
    );

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    controllerOf(tester).move(const LatLng(51.40, -2.40), 10);
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const ValueKey('map-locate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.drag(find.byType(FlutterMap), const Offset(60, 0));
    await tester.pump();
    final chosen = controllerOf(tester).camera.center;

    positions.add((lat: 51.50, lon: -2.65, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      controllerOf(tester).camera.center.longitude,
      closeTo(chosen.longitude, 1e-9),
      reason: 'a fix after a pan must not yank the map back',
    );
    await unmount(tester);
  });

  testWidgets('find-me with a live fix does not restart the stream', (
    tester,
  ) async {
    var starts = 0;
    final positions = StreamController<PositionFix>.broadcast();
    addTearDown(positions.close);
    Stream<PositionFix> factory() {
      starts++;
      return positions.stream;
    }

    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: factory,
      initialView: (lat: 51.45, lon: -2.59),
    );

    positions.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    controllerOf(tester).move(const LatLng(51.40, -2.40), 10);
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const ValueKey('map-locate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(starts, 1);
    final camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(51.45, 1e-9));
    expect(camera.center.longitude, closeTo(-2.59, 1e-9));
    expect(camera.zoom, 14);
    await unmount(tester);
  });

  testWidgets('the locate button sits at the bottom right', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    controllerOf(tester).move(const LatLng(51.40, -2.40), 14);
    await tester.pump(const Duration(milliseconds: 50));

    final screen = tester.getSize(find.byType(Scaffold));
    final button = find.byKey(const ValueKey('map-locate'));
    expect(tester.getBottomRight(button).dx, closeTo(screen.width - 12, 1));
    expect(tester.getBottomRight(button).dy, closeTo(screen.height - 12, 1));
  });

  testWidgets('the locate button stays at the bottom right while centred', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    expect(find.byKey(const ValueKey('map-locate')), findsOneWidget);

    controllerOf(tester).move(const LatLng(51.40, -2.40), 14);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('map-locate')), findsOneWidget);
  });

  testWidgets('the dot marks the fix', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    final camera = controllerOf(tester).camera;
    final dot = tester.getCenter(find.byKey(const ValueKey('user-dot')));
    final at = camera.latLngToScreenOffset(const LatLng(51.45, -2.59));
    expect(dot.dx, closeTo(at.dx, 1));
    expect(dot.dy, closeTo(at.dy, 1));
  });

  testWidgets('locate recentres at 14 on the current fix', (tester) async {
    final fixes = StreamController<PositionFix>();
    addTearDown(fixes.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () => fixes.stream,
    );
    fixes.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.drag(find.byType(FlutterMap), const Offset(60, 0));
    await tester.pump();
    controllerOf(tester).move(const LatLng(51.40, -2.40), 10);
    await tester.pump(const Duration(milliseconds: 50));
    fixes.add((lat: 51.50, lon: -2.65, at: DateTime.now()));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('map-locate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final camera = controllerOf(tester).camera;
    expect(camera.center.latitude, closeTo(51.50, 1e-9));
    expect(camera.center.longitude, closeTo(-2.65, 1e-9));
    expect(camera.zoom, 14);

    // The dot follows the live fix, not the first load.
    final dot = tester.getCenter(find.byKey(const ValueKey('user-dot')));
    final at = camera.latLngToScreenOffset(const LatLng(51.50, -2.65));
    expect(dot.dx, closeTo(at.dx, 1));
    expect(dot.dy, closeTo(at.dy, 1));
  });

  testWidgets('locate searches the view it flies to', (tester) async {
    final requests = <Request>[];
    final fixes = StreamController<PositionFix>();
    addTearDown(fixes.close);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
      positions: () => fixes.stream,
    );
    fixes.add((lat: 51.45, lon: -2.59, at: DateTime.now()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // A view far from the fix, at a zoom whose 3x box does not cover it.
    controllerOf(tester).move(const LatLng(51.30, -2.30), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    final before = searchRequests(requests).length;

    fixes.add((lat: 51.50, lon: -2.65, at: DateTime.now()));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('map-locate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    final searches = searchRequests(requests);
    expect(searches.length, before + 1);
    final params = searches.last.url.queryParameters;
    expect(params['origin'], '51.5,-2.65');
    final box = params['box']!.split(',').map(double.parse).toList();
    expect(box[0], greaterThan(51.5));
    expect(box[1], lessThan(-2.65));
    expect(box[2], lessThan(51.5));
    expect(box[3], greaterThan(-2.65));
  });

  testWidgets('a successful locate clears the location error card', (
    tester,
  ) async {
    var calls = 0;
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () {
        if (calls++ == 0) {
          return Stream.error(
            LocationException('Location services are off — turn them on'),
          );
        }
        return Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now()));
      },
    );
    const message = 'Location services are off — turn them on';
    expect(find.text(message), findsOneWidget);

    // The card keeps 16 dp from the right edge, the button 12: the strip
    // between them is where the button stays reachable behind the card.
    final button = tester.getRect(find.byKey(const ValueKey('map-locate')));
    final screen = tester.getSize(find.byType(Scaffold));
    await tester.tapAt(Offset(screen.width - 14, button.center.dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(message), findsNothing);
    expect(find.byKey(const ValueKey('user-dot')), findsOneWidget);
  });

  testWidgets('the error card covers the locate button', (tester) async {
    var calls = 0;
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      positions: () {
        if (calls++ == 0) {
          return Stream.error(
            LocationException('Location services are off — turn them on'),
          );
        }
        return Stream.value((lat: 51.50, lon: -2.65, at: DateTime.now()));
      },
    );
    final before = controllerOf(tester).camera.center;

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('map-locate'))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controllerOf(tester).camera.center, before);
    expect(find.byKey(const ValueKey('locate-busy')), findsNothing);
  });

  testWidgets('the pin card covers the locate button', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    controllerOf(tester).move(const LatLng(51.448, -2.585), 14);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    final before = controllerOf(tester).camera.center;

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('map-locate'))),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(controllerOf(tester).camera.center, before);
  });

  testWidgets('the pill spins from the first frame until pins land', (
    tester,
  ) async {
    final answer = Completer<Response>();
    final client = await clientWithHttp(mockSearchClient((_) => answer.future));

    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: client,
          onSessionExpired: () {},
          positionStream: () =>
              Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('loading-pill')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('loading-pill')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.byType(CircularProgressIndicator),
      findsOneWidget,
      reason: 'the full-screen spinner is gone; the pill owns the only one',
    );

    await tester.pump(const Duration(milliseconds: 200));
    answer.complete(Response(fixtureRaw, 200));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the credit keeps the left corner while the pill is out', (
    tester,
  ) async {
    final answer = Completer<Response>();
    final client = await clientWithHttp(mockSearchClient((_) => answer.future));

    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: client,
          onSessionExpired: () {},
          positionStream: () =>
              Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();

    final credit = tester.getRect(find.byKey(const ValueKey('map-credit')));
    final mark = tester.getRect(find.byIcon(Icons.copyright));
    final pill = tester.getRect(find.byKey(const ValueKey('loading-pill')));
    expect(credit.left, 12);
    expect(mark.left, 12);
    expect(
      pill.center.dy,
      closeTo(mark.center.dy, 0.5),
      reason: 'the © sits on the pill centre line',
    );
    expect(
      pill.left - mark.right,
      inInclusiveRange(4, 10),
      reason: 'the pill sits just right of the ©',
    );

    await tester.tapAt(Offset(pill.left + 2, pill.center.dy));
    await tester.pump();
    expect(
      find.text('Map data'),
      findsNothing,
      reason: 'a tap on the pill must not fall through to the ©',
    );

    answer.complete(Response(fixtureRaw, 200));
    await tester.pump();
    await tester.pump();

    expect(
      tester.getRect(find.byKey(const ValueKey('map-credit'))).left,
      credit.left,
      reason: 'the © moved when the pill left',
    );
    await unmount(tester);
  });

  testWidgets('the pill is hidden while an error card is up', (tester) async {
    final answer = Completer<Response>();
    final client = await clientWithHttp(mockSearchClient((_) => answer.future));

    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: client,
          onSessionExpired: () {},
          positionStream: () =>
              Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
          mapLayer: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    answer.complete(Response('', 500));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('try again'), findsOneWidget);
    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    // The credit is not the loader: it stays while the card is up.
    expect(find.byType(MapCredit), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('tapping the credit shows the attribution', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );

    await tester.tap(find.byType(MapCredit));
    await tester.pumpAndSettle();

    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    expect(find.textContaining('OpenFreeMap'), findsOneWidget);
    expect(find.textContaining('OpenMapTiles'), findsOneWidget);
    for (final label in [
      'Map tiles by OpenFreeMap',
      '© OpenMapTiles',
      '© OpenStreetMap contributors, under the ODbL',
    ]) {
      final target = find.ancestor(
        of: find.text(label),
        matching: find.byType(InkWell),
      );
      expect(
        tester.getSize(target).height,
        greaterThanOrEqualTo(48),
        reason: 'attribution links are 48 dp touch targets',
      );
    }

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.textContaining('OpenStreetMap contributors'), findsNothing);
    expect(find.textContaining('OpenFreeMap'), findsNothing);
    await unmount(tester);
  });

  testWidgets('a found log turns the selected pin green', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    final popup = tester.widget<PinPopup>(find.byType(PinPopup));
    popup.onLogged!(2);
    await tester.pump();

    final pin = tester.widget<CachePin>(
      find.descendant(
        of: find.byKey(const ValueKey('pin-selected-GC9XKQ1')),
        matching: find.byType(CachePin),
      ),
    );
    expect(pin.userFound, isTrue);
    expect(pin.userDidNotFind, isFalse);
    await unmount(tester);
  });

  testWidgets('a DNF log turns the selected pin red', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    final popup = tester.widget<PinPopup>(find.byType(PinPopup));
    popup.onLogged!(3);
    await tester.pump();

    final pin = tester.widget<CachePin>(
      find.descendant(
        of: find.byKey(const ValueKey('pin-selected-GC9XKQ1')),
        matching: find.byType(CachePin),
      ),
    );
    expect(pin.userFound, isFalse);
    expect(pin.userDidNotFind, isTrue);
    await unmount(tester);
  });

  testWidgets('deleting my only find clears the pin', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    final popup = tester.widget<PinPopup>(find.byType(PinPopup));
    popup.onLogged!(2);
    await tester.pump();
    popup.onLogState!(false, false);
    await tester.pump();

    final pin = tester.widget<CachePin>(
      find.descendant(
        of: find.byKey(const ValueKey('pin-selected-GC9XKQ1')),
        matching: find.byType(CachePin),
      ),
    );
    expect(pin.userFound, isFalse);
    expect(pin.userDidNotFind, isFalse);
    await unmount(tester);
  });

  testWidgets(
    'the Map / List switch sits at the top centre, clear of the compass',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpScreen(
        tester,
        client: await clientWith(fixtureRaw),
        onSessionExpired: () {},
      );
      final screen = tester.getSize(find.byType(Scaffold));
      final switchRect = tester.getRect(
        find.byKey(const ValueKey('map-list-switch')),
      );
      final compass = tester.getRect(find.byKey(const ValueKey('map-compass')));
      expect(switchRect.center.dx, closeTo(screen.width / 2, 1));
      expect(switchRect.top, closeTo(12, 1));
      expect(switchRect.right, lessThanOrEqualTo(compass.left - 8));
      expect(
        tester.getSize(find.byKey(const ValueKey('map-view-button'))).height,
        greaterThanOrEqualTo(48),
      );
      await unmount(tester);
    },
  );

  testWidgets('List shows the loaded fixture caches sorted by distance', (
    tester,
  ) async {
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final searchesBefore = searchRequests(requests).length;
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(find.byType(MapCacheList), findsOneWidget);
    final geocodes = tester
        .widgetList<CacheSummaryTile>(find.byType(CacheSummaryTile))
        .map((tile) => tile.cache.geocode)
        .toList();
    expect(geocodes, ['GC7T4PZ', 'GC9XKQ1', 'GC8MQR7J']);
    expect(searchRequests(requests).length, searchesBefore);
    expect(find.byType(FlutterMap), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('leaving List fades the list over the map before removing it', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pumpAndSettle();
    expect(find.byType(MapCacheList), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('map-view-button')));
    await tester.pump();
    expect(find.byType(MapCacheList), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MapCacheList), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(MapCacheList), findsNothing);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('List hides compass, locate, credit and loading pills', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWithHttp(stallingClient()),
      onSessionExpired: () {},
    );
    expect(find.byKey(const ValueKey('loading-pill')), findsOneWidget);
    controllerOf(tester).move(const LatLng(51.5, -2.6), 14);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('map-locate')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-compass')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-credit')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(find.byKey(const ValueKey('map-compass')), findsNothing);
    expect(find.byKey(const ValueKey('map-locate')), findsNothing);
    expect(find.byKey(const ValueKey('map-credit')), findsNothing);
    expect(find.byKey(const ValueKey('loading-pill')), findsNothing);
    expect(find.byKey(const ValueKey('map-list-switch')), findsOneWidget);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();
    await unmount(tester);
  });

  testWidgets('a drag on List does not pan the map', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    final centre = controllerOf(tester).camera.center;
    await tester.drag(find.byType(MapCacheList), const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(controllerOf(tester).camera.center, centre);
    await unmount(tester);
  });

  testWidgets('List opened before pins land shows a spinner', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWithHttp(stallingClient()),
      onSessionExpired: () {},
    );
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('No caches loaded here'), findsNothing);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();
    await unmount(tester);
  });

  testWidgets(
    'a visible list row returns to the map, centres on the cache, and opens its card',
    (tester) async {
      await pumpScreen(
        tester,
        client: await clientWith(fixtureRaw),
        onSessionExpired: () {},
      );
      await tester.tap(find.byKey(const ValueKey('list-view-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('map-list-GC7T4PZ')));
      await tester.pump();
      expect(find.byType(MapCacheList), findsOneWidget);
      expect(find.byType(PinPopup), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(MapCacheList), findsNothing);
      expect(
        tester.widget<PinPopup>(find.byType(PinPopup)).cache.geocode,
        'GC7T4PZ',
      );
      expect(
        controllerOf(tester).camera.center.latitude,
        closeTo(51.45003, 1e-4),
      );
      expect(
        controllerOf(tester).camera.center.longitude,
        closeTo(-2.58344, 1e-4),
      );
      await unmount(tester);
    },
  );

  testWidgets(
    'a loaded list row outside the visible map centres on that cache',
    (tester) async {
      await pumpScreen(
        tester,
        client: await clientWith(fixtureRaw),
        onSessionExpired: () {},
      );
      await zoomTo(tester, 17);
      await tester.tap(find.byKey(const ValueKey('list-view-button')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('map-list-GC8MQR7J')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final popup = tester.widget<PinPopup>(find.byType(PinPopup));
      expect(popup.cache.geocode, 'GC8MQR7J');
      expect(
        controllerOf(tester).camera.center.latitude,
        closeTo(51.45902, 1e-4),
      );
      expect(
        controllerOf(tester).camera.center.longitude,
        closeTo(-2.59013, 1e-4),
      );
      await unmount(tester);
    },
  );

  testWidgets('a premium row is listed with an estimated distance and no pin', (
    tester,
  ) async {
    final body = jsonEncode({
      'total': 3,
      'results': [
        {
          'code': 'GCNEAR',
          'name': 'Near',
          'geocacheType': 2,
          'postedCoordinates': {'latitude': 51.451, 'longitude': -2.59},
        },
        {
          'code': 'GCPREM',
          'name': 'Locked',
          'geocacheType': 8,
          'premiumOnly': true,
        },
        {
          'code': 'GCFAR',
          'name': 'Far',
          'geocacheType': 2,
          'postedCoordinates': {'latitude': 51.453, 'longitude': -2.59},
        },
      ],
    });
    await pumpScreen(
      tester,
      client: await clientWith(body),
      onSessionExpired: () {},
    );
    expect(find.byKey(const ValueKey('pin-GCPREM')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    final tile = tester.widget<CacheSummaryTile>(
      find.byKey(const ValueKey('map-list-GCPREM')),
    );
    expect(tile.estimatedDistance, isTrue);
    expect(tile.distanceMeters, 200);
    expect(find.text('~200 m'), findsOneWidget);
    final centre = controllerOf(tester).camera.center;
    await tester.tap(find.byKey(const ValueKey('map-list-GCPREM')));
    await tester.pump();
    expect(find.byType(MapCacheList), findsNothing);
    expect(
      tester.widget<PinPopup>(find.byType(PinPopup)).cache.geocode,
      'GCPREM',
    );
    expect(controllerOf(tester).camera.center, centre);
    await unmount(tester);
  });

  testWidgets('a coordinate-less premium row has no pin at 0,0', (
    tester,
  ) async {
    final body = jsonEncode({
      'total': 2,
      'results': [
        {
          'code': 'GCPREM',
          'name': 'Locked',
          'geocacheType': 8,
          'premiumOnly': true,
        },
        {
          'code': 'GCZERO',
          'name': 'Zero',
          'geocacheType': 2,
          'postedCoordinates': {'latitude': 0.0, 'longitude': 0.0},
        },
      ],
    });
    await pumpScreen(
      tester,
      client: await clientWith(body),
      onSessionExpired: () {},
      positions: () => Stream.value((lat: 0.0, lon: 0.0, at: DateTime.now())),
      initialView: (lat: 0.0, lon: 0.0),
    );
    expect(find.byKey(const ValueKey('pin-GCPREM')), findsNothing);
    expect(find.byKey(const ValueKey('pin-GCZERO')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Android Back in List returns to the map', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(find.byType(MapCacheList), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(MapCacheList), findsNothing);
    expect(find.byType(FlutterMap), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a cache chosen in another tab leaves List and opens its card', (
    tester,
  ) async {
    final focus = MapFocusController();
    addTearDown(focus.dispose);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
      focus: focus,
    );
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    focus.show(
      const Cache(
        geocode: 'GC9XKQ1',
        name: 'Riverside Walk',
        typeId: 2,
        typeName: 'Traditional Cache',
        lat: 51.45451,
        lon: -2.58791,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MapCacheList), findsNothing);
    expect(find.byType(PinPopup), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('opening a cache from another tab loads the caches around it', (
    tester,
  ) async {
    final nearBody = searchResponse([jsonPin('GCNEAR', 52.0005, -1.0005)]);
    final requests = <Request>[];
    final client = await clientWithHttp(
      mockSearchClient((request) {
        final origin = request.url.queryParameters['origin'] ?? '';
        final lat = double.tryParse(origin.split(',').first);
        final near = lat != null && (lat - 52.0).abs() < 0.1;
        return near ? nearBody : Response(fixtureRaw, 200);
      }, requests: requests),
    );
    final focus = MapFocusController();
    addTearDown(focus.dispose);
    final store = LoadedCacheStore();
    await pumpScreen(
      tester,
      client: client,
      cacheStore: store,
      focus: focus,
      onSessionExpired: () {},
    );

    focus.show(mapCache('GCJUMP', lat: 52.0, lon: -1.0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(PinPopup), findsOneWidget);
    expect(
      tester.widget<PinPopup>(find.byType(PinPopup)).cache.geocode,
      'GCJUMP',
    );
    expect(
      searchRequests(requests).any((request) {
        final origin = request.url.queryParameters['origin'] ?? '';
        final lat = double.tryParse(origin.split(',').first);
        return lat != null && (lat - 52.0).abs() < 0.1;
      }),
      isTrue,
    );
    expect(store.allCaches().any((c) => c.geocode == 'GCJUMP'), isTrue);
    expect(find.byKey(const ValueKey('pin-GCNEAR')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a logged cache updates its retained copy', (tester) async {
    final store = LoadedCacheStore();
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      cacheStore: store,
      onSessionExpired: () {},
    );
    await openFirstPin(tester);

    final popup = tester.widget<PinPopup>(find.byType(PinPopup));
    popup.onLogged!(2);
    await tester.pump();

    expect(
      store.allCaches().firstWhere((c) => c.geocode == 'GC9XKQ1').userFound,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    final tile = tester.widget<CacheSummaryTile>(
      find.byKey(const ValueKey('map-list-GC9XKQ1')),
    );
    expect(tile.cache.userFound, isTrue);
    await unmount(tester);
  });

  testWidgets('the open cache is protected from eviction', (tester) async {
    final store = cachedStore([mapCache('GCKEEP')], maxCaches: 5);
    final client = await clientWithHttp(
      mockSearchClient((request) {
        final parts = (request.url.queryParameters['origin'] ?? '51.45,-2.59')
            .split(',')
            .map(double.parse)
            .toList();
        final lat = parts[0];
        final lon = parts[1];
        return searchResponse([
          jsonPin('GCS${lat.floor()}1', lat + 0.0003, lon),
          jsonPin('GCS${lat.floor()}2', lat + 0.0006, lon),
        ]);
      }),
    );
    await pumpScreen(
      tester,
      client: client,
      cacheStore: store,
      onSessionExpired: () {},
    );
    await tester.tap(find.byKey(const ValueKey('pin-GCKEEP')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    for (final lat in [52.0, 53.0, 54.0]) {
      await moveMap(tester, LatLng(lat, -1.0));
    }

    expect(store.cacheCount, lessThanOrEqualTo(5));
    expect(store.allCaches().any((c) => c.geocode == 'GCKEEP'), isTrue);
    expect(
      store.allCaches().any((c) => c.geocode.startsWith('GCS52')),
      isFalse,
    );
    expect(store.allCaches().any((c) => c.geocode.startsWith('GCS54')), isTrue);
    expect(find.byKey(const ValueKey('pin-GCS541')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a new area survives eviction at the cache cap', (tester) async {
    final store = LoadedCacheStore();
    for (var i = 0; i < 4; i++) {
      final box = SearchBox(
        maxLat: 55.0 + i,
        minLon: -4.0,
        minLat: 54.0 + i,
        maxLon: -3.0,
      );
      store.storeComplete(
        box: box,
        caches: [
          for (var j = 0; j < 500; j++)
            mapCache('GCO$i-$j', lat: box.minLat, lon: box.minLon),
        ],
        now: DateTime.now(),
      );
    }
    final client = await clientWithHttp(
      mockSearchClient((_) => searchResponse([jsonPin('GCNEW', 51.45, -2.59)])),
    );
    await pumpScreen(
      tester,
      client: client,
      cacheStore: store,
      onSessionExpired: () {},
    );

    expect(store.cacheCount, lessThanOrEqualTo(2000));
    expect(find.byKey(const ValueKey('pin-GCNEW')), findsOneWidget);
    expect(store.allCaches().any((c) => c.geocode == 'GCO0-0'), isFalse);
    expect(store.allCaches().any((c) => c.geocode == 'GCO3-0'), isTrue);
    await unmount(tester);
  });

  testWidgets('switching to List closes an open card', (tester) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);
    expect(find.byType(PinPopup), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(find.byType(PinPopup), findsNothing);
    expect(find.byType(MapCacheList), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the expanded pin card covers the Map / List switch', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFirstPin(tester);
    await tester.drag(find.text('Riverside Walk'), const Offset(0, -400));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byKey(const ValueKey('map-list-switch')));
    await tester.tapAt(Offset(rect.center.dx, rect.bottom - 4));
    await tester.pump();
    expect(find.byType(MapCacheList), findsNothing);
    expect(find.byType(PinPopup), findsOneWidget);
    await unmount(tester);
  });

  testWidgets(
    'Retry on a failed search from List returns to the map and searches again',
    (tester) async {
      final requests = <Request>[];
      await pumpScreen(
        tester,
        client: await clientWith(
          fixtureRaw,
          searchStatus: 500,
          requests: requests,
        ),
        onSessionExpired: () {},
      );
      expect(find.textContaining('HTTP 500'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('list-view-button')));
      await tester.pump();
      expect(find.textContaining('HTTP 500'), findsOneWidget);
      final searchesBefore = searchRequests(requests).length;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(MapCacheList), findsNothing);
      expect(searchRequests(requests).length, greaterThan(searchesBefore));
      await unmount(tester);
    },
  );

  testWidgets('List order follows the first fix and then holds', (
    tester,
  ) async {
    final positions = StreamController<PositionFix>();
    addTearDown(positions.close);
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
      positions: () => positions.stream,
      initialView: (lat: 51.45, lon: -2.59),
    );
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    List<String> order() => tester
        .widgetList<CacheSummaryTile>(find.byType(CacheSummaryTile))
        .map((tile) => tile.cache.geocode)
        .toList();
    expect(order(), ['GC7T4PZ', 'GC9XKQ1', 'GC8MQR7J']);

    positions.add((lat: 51.45902, lon: -2.59013, at: DateTime.now()));
    await tester.pump();
    expect(order(), ['GC8MQR7J', 'GC9XKQ1', 'GC7T4PZ']);
    final searchesBefore = searchRequests(requests).length;
    final distances = tester
        .widgetList<CacheSummaryTile>(find.byType(CacheSummaryTile))
        .map((tile) => tile.distanceMeters)
        .toList();

    positions.add((lat: 51.45003, lon: -2.58344, at: DateTime.now()));
    await tester.pump();
    expect(order(), ['GC8MQR7J', 'GC9XKQ1', 'GC7T4PZ']);
    expect(
      tester
          .widgetList<CacheSummaryTile>(find.byType(CacheSummaryTile))
          .map((tile) => tile.distanceMeters)
          .toList(),
      distances,
    );
    expect(searchRequests(requests).length, searchesBefore);
    await unmount(tester);
  });

  testWidgets('the filter button sits top right, clear of the switch', (
    tester,
  ) async {
    usePhone(tester, size: const Size(320, 640));
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    final screen = tester.getSize(find.byType(Scaffold));
    final filter = tester.getRect(
      find.byKey(const ValueKey('map-filter-button')),
    );
    final switchRect = tester.getRect(
      find.byKey(const ValueKey('map-list-switch')),
    );
    expect(filter.size, const Size(48, 48));
    expect(filter.right, closeTo(screen.width - 12, 1));
    expect(filter.top, closeTo(12, 1));
    expect(switchRect.center.dx, closeTo(screen.width / 2, 1));
    expect(switchRect.right, lessThanOrEqualTo(filter.left - 8));

    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    final listFilter = tester.getRect(
      find.byKey(const ValueKey('map-filter-button')),
    );
    expect(listFilter.top, closeTo(filter.top, 0.01));
    expect(listFilter.right, closeTo(filter.right, 0.01));
    expect(find.byKey(const ValueKey('map-compass')), findsNothing);
    await unmount(tester);
  });

  testWidgets('the filter narrows map pins and List and Clear restores both', (
    tester,
  ) async {
    usePhone(tester);
    final requests = <Request>[];
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw, requests: requests),
      onSessionExpired: () {},
    );
    final searchesBefore = searchRequests(requests).length;

    await excludeEventType(tester);
    expect(find.byKey(const ValueKey('pin-GC7T4PZ')), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-GC8MQR7J')), findsOneWidget);
    expect(
      tester.widget<MapFilterButton>(find.byType(MapFilterButton)).activeCount,
      1,
    );

    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(listCodes(tester), ['GC9XKQ1', 'GC8MQR7J']);

    await openFilter(tester);
    await tester.tap(find.byKey(const ValueKey('filter-clear')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();
    expect(listCodes(tester), ['GC7T4PZ', 'GC9XKQ1', 'GC8MQR7J']);

    await tester.tap(find.byKey(const ValueKey('map-view-button')));
    await tester.pump();
    expect(find.byKey(const ValueKey('pin-GC7T4PZ')), findsOneWidget);
    expect(
      tester.widget<MapFilterButton>(find.byType(MapFilterButton)).activeCount,
      0,
    );
    expect(searchRequests(requests).length, searchesBefore);
    await unmount(tester);
  });

  testWidgets('a filtered empty List explains why and clears the filter', (
    tester,
  ) async {
    usePhone(tester);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFilter(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('filter-found-yes')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-found-yes')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(find.text('No caches match this filter'), findsOneWidget);
    expect(find.text('No caches loaded here'), findsNothing);
    await tester.tap(find.text('Clear filter'));
    await tester.pump();
    expect(listCodes(tester), ['GC7T4PZ', 'GC9XKQ1', 'GC8MQR7J']);
    expect(
      tester.widget<MapFilterButton>(find.byType(MapFilterButton)).activeCount,
      0,
    );
    await unmount(tester);
  });

  testWidgets('a free account can filter Premium caches on map and List', (
    tester,
  ) async {
    usePhone(tester);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await openFilter(tester);
    expect(find.byKey(const ValueKey('filter-premium-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('filter-premium-yes')), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('filter-premium-yes')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-premium-yes')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pin-GC8MQR7J')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsNothing);
    expect(find.byKey(const ValueKey('pin-GC7T4PZ')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(listCodes(tester), ['GC8MQR7J']);
    await unmount(tester);
  });

  testWidgets('the filter closes a selected card it excludes', (tester) async {
    usePhone(tester);
    await pumpScreen(
      tester,
      client: await clientWith(fixtureRaw),
      onSessionExpired: () {},
    );
    await tester.tap(find.byKey(const ValueKey('pin-GC7T4PZ')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(PinPopup), findsOneWidget);

    await excludeEventType(tester);
    expect(find.byType(PinPopup), findsNothing);
    await unmount(tester);
  });

  testWidgets('the filter still narrows a later search answer', (tester) async {
    usePhone(tester);
    var body = fixtureRaw;
    final client = await clientWithHttp(
      mockSearchClient((_) => Response(body, 200)),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    await excludeEventType(tester);

    body = jsonEncode({
      'total': 2,
      'results': [
        {
          'code': 'GCNEWEVENT',
          'name': 'New Event',
          'geocacheType': 6,
          'cacheStatus': 0,
          'postedCoordinates': {'latitude': 52.0, 'longitude': -1.0},
        },
        {
          'code': 'GCNEWTRAD',
          'name': 'New Traditional',
          'geocacheType': 2,
          'cacheStatus': 0,
          'postedCoordinates': {'latitude': 52.0, 'longitude': -1.0},
        },
      ],
    });
    controllerOf(tester).move(const LatLng(52.0, -1.0), 14);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('pin-GCNEWTRAD')), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-GCNEWEVENT')), findsNothing);
    await unmount(tester);
  });

  testWidgets('a search that finishes while List is open updates the list', (
    tester,
  ) async {
    final response = Completer<Response>();
    final client = await clientWithHttp(
      mockSearchClient((_) => response.future),
    );
    await pumpScreen(tester, client: client, onSessionExpired: () {});
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    response.complete(Response(fixtureRaw, 200));
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widgetList<CacheSummaryTile>(find.byType(CacheSummaryTile))
          .map((tile) => tile.cache.geocode)
          .toList(),
      ['GC7T4PZ', 'GC9XKQ1', 'GC8MQR7J'],
    );
    expect(find.text('No caches loaded here'), findsNothing);
    await unmount(tester);
  });
}
