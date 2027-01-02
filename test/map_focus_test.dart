import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:kitko/map/map_focus.dart';
import 'package:kitko/map/map_reference.dart';
import 'package:kitko/map/map_screen.dart';
import 'package:kitko/map/pin_popup.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  const remote = Cache(
    geocode: 'GCREMOTE',
    name: 'Far away cache',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 52.0,
    lon: -3.0,
  );

  Future<({MapFocusController focus, MapReference reference})> pumpMap(
    WidgetTester tester, {
    String Function(Uri url)? body,
  }) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response(
          body?.call(request.url) ?? '{"total":0,"results":[]}',
          200,
        );
      }),
    );
    final reference = MapReference();
    final focus = MapFocusController();

    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: client,
          onSessionExpired: () {},
          positionStream: () =>
              Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
          mapLayer: const SizedBox.shrink(),
          mapReference: reference,
          focus: focus,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // The viewport search resolves after the last pump; rebuild its pins.
    await tester.pump();
    return (focus: focus, reference: reference);
  }

  const premium = Cache(
    geocode: 'GC9XKQ2',
    name: 'Members Only',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 0,
    lon: 0,
    hasCoordinates: false,
    premiumOnly: true,
  );

  test('distanceTo is null for a cache with no coordinates', () {
    final reference = MapReference()..centre = (lat: 51.45, lon: -2.59);

    expect(reference.distanceTo(premium), isNull);
  });

  testWidgets('a cache without coordinates opens its card, without a pin', (
    tester,
  ) async {
    final map = await pumpMap(tester);

    map.focus.show(premium);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(PinPopup), findsOneWidget);
    expect(find.text('Members Only'), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-selected-GC9XKQ2')), findsNothing);
    final flutterMap = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(
      flutterMap.mapController!.camera.center.latitude,
      closeTo(51.45, 0.01),
    );
    expect(find.textContaining(' km'), findsNothing);
  });

  testWidgets('an outside request centres the map and opens the card', (
    tester,
  ) async {
    final map = await pumpMap(tester);
    final focus = map.focus;
    final reference = map.reference;

    expect(reference.user?.lat, 51.45);
    expect(reference.centre?.lat, closeTo(51.45, 0.01));

    focus.show(remote);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('pin-selected-GCREMOTE')), findsOneWidget);
    expect(find.byType(PinPopup), findsOneWidget);
    final flutterMap = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(
      flutterMap.mapController!.camera.center.latitude,
      closeTo(52.0, 0.01),
    );
    expect(
      flutterMap.mapController!.camera.center.longitude,
      closeTo(-3.0, 0.01),
    );

    focus.close();
    await tester.pump();
    expect(find.byType(PinPopup), findsNothing);
  });

  testWidgets('a place request centres the map without a card', (tester) async {
    final focus = (await pumpMap(tester)).focus;
    focus.showPlace(lat: 53.4808, lon: -2.2426);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.mapController!.camera.center.latitude, closeTo(53.4808, 0.01));
    expect(map.mapController!.camera.center.longitude, closeTo(-2.2426, 0.01));
    expect(map.mapController!.camera.zoom, closeTo(14.0, 0.01));
    expect(find.byType(PinPopup), findsNothing);
  });

  testWidgets('a coordinate request centres at zoom 16 and shows a pin', (
    tester,
  ) async {
    final focus = (await pumpMap(tester)).focus;
    focus.showCoordinate(lat: 53.4808, lon: -2.2426);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.mapController!.camera.center.latitude, closeTo(53.4808, 0.01));
    expect(map.mapController!.camera.center.longitude, closeTo(-2.2426, 0.01));
    expect(map.mapController!.camera.zoom, closeTo(16.0, 0.01));
    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsOneWidget);
    expect(find.byKey(const ValueKey('coordinate-pin')), findsOneWidget);
    final marker = tester
        .widget<MarkerLayer>(find.byKey(const ValueKey('coordinate-pin-layer')))
        .markers
        .single;
    expect(marker.width, 48);
    expect(marker.height, 48);
    expect(marker.alignment, Alignment.topCenter);
    expect(
      tester.getSize(find.byKey(const ValueKey('coordinate-pin'))),
      const Size(34, 38),
    );
    final caption = find.byKey(const ValueKey('coordinate-caption'));
    expect(caption, findsOneWidget);
    expect(find.text('N 53° 28.848 W 002° 14.556'), findsOneWidget);
    expect(find.byType(PinPopup), findsNothing);
    expect(
      tester.getCenter(caption).dy,
      closeTo(
        tester.getCenter(find.byKey(const ValueKey('map-credit'))).dy,
        0.5,
      ),
    );
    expect(
      tester.getCenter(caption).dy,
      closeTo(
        tester.getCenter(find.byKey(const ValueKey('map-locate'))).dy,
        0.5,
      ),
    );
    expect(tester.getSize(caption).height, greaterThanOrEqualTo(34));

    final semantics = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel('Searched coordinate, N 53° 28.848 W 002° 14.556'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  Future<void> pumpCoordinate(
    WidgetTester tester,
    MapFocusController focus,
  ) async {
    focus.showCoordinate(lat: 53.4808, lon: -2.2426);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('a coordinate pin clears when a marker is tapped', (
    tester,
  ) async {
    final map = await pumpMap(
      tester,
      body: (_) => jsonEncode({
        'total': 1,
        'results': [
          {
            'code': 'GC9XKQ1',
            'name': 'Riverside Walk',
            'geocacheType': 2,
            'postedCoordinates': {'latitude': 51.449, 'longitude': -2.589},
          },
        ],
      }),
    );
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
    map.focus.showCoordinate(lat: 51.45, lon: -2.59);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pin-GC9XKQ1')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsNothing);
    expect(find.byType(PinPopup), findsOneWidget);
  });

  testWidgets('a coordinate pin clears for a cache without coordinates', (
    tester,
  ) async {
    final map = await pumpMap(tester);
    await pumpCoordinate(tester, map.focus);

    map.focus.show(premium);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsNothing);
    expect(find.byType(PinPopup), findsOneWidget);
  });

  testWidgets('a coordinate pin stays while the map pans', (tester) async {
    final map = await pumpMap(tester);
    await pumpCoordinate(tester, map.focus);

    await tester.drag(find.byType(FlutterMap), const Offset(60, 0));
    await tester.pump();

    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsOneWidget);
  });

  testWidgets('tapping the coordinate caption returns to the pin', (
    tester,
  ) async {
    final map = await pumpMap(tester);
    await pumpCoordinate(tester, map.focus);
    final controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;

    await tester.drag(find.byType(FlutterMap), const Offset(160, 0));
    await tester.pump();
    expect(controller.camera.center.longitude, isNot(closeTo(-2.2426, 0.001)));

    expect(find.byIcon(PhosphorIconsRegular.crosshair), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Centre on searched coordinate, N 53° 28.848 W 002° 14.556',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('coordinate-caption')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controller.camera.center.latitude, closeTo(53.4808, 0.01));
    expect(controller.camera.center.longitude, closeTo(-2.2426, 0.01));
    expect(controller.camera.zoom, closeTo(16.0, 0.01));
  });

  testWidgets('a place or cache selection clears the coordinate pin', (
    tester,
  ) async {
    final focus = (await pumpMap(tester)).focus;
    focus.showCoordinate(lat: 53.4808, lon: -2.2426);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsOneWidget);

    focus.showPlace(lat: 51.45, lon: -2.59);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsNothing);
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.mapController!.camera.zoom, closeTo(14.0, 0.01));

    focus.showCoordinate(lat: 53.4808, lon: -2.2426);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    focus.show(remote);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsNothing);
  });

  testWidgets('a focused cache uses the map copy with the known type', (
    tester,
  ) async {
    final map = await pumpMap(
      tester,
      body: (_) => jsonEncode({
        'total': 1,
        'results': [
          {
            'code': 'GCREMOTE',
            'name': 'Far away cache',
            'geocacheType': 2,
            'postedCoordinates': {'latitude': 51.46, 'longitude': -2.6},
          },
        ],
      }),
    );
    expect(find.byKey(const ValueKey('pin-GCREMOTE')), findsOneWidget);

    map.focus.show(
      const Cache(
        geocode: 'GCREMOTE',
        name: 'GCREMOTE',
        typeId: null,
        typeName: 'Cache',
        lat: 51.46,
        lon: -2.6,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Far away cache'), findsOneWidget);
    expect(find.text('Traditional Cache'), findsOneWidget);
    expect(find.text('Cache'), findsNothing);
  });

  testWidgets('a focused cache replaces an unusable map copy', (tester) async {
    // The cache is in the view the map flies to, so its search keeps the pin.
    final map = await pumpMap(
      tester,
      body: (url) => url.queryParameters['origin']!.startsWith('52.0')
          ? jsonEncode({
              'total': 1,
              'results': [
                {
                  'code': 'GCREMOTE',
                  'name': 'Far away cache',
                  'geocacheType': 2,
                  'postedCoordinates': {'latitude': 52.0, 'longitude': -3.0},
                },
              ],
            })
          : '{"total":0,"results":[]}',
    );

    map.focus.show(Cache.unresolved('GCREMOTE', name: 'GCREMOTE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    map.focus.show(remote);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    map.focus.close();
    await tester.pump();

    expect(find.byKey(const ValueKey('pin-GCREMOTE')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pin-GCREMOTE')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('Traditional Cache'), findsOneWidget);
  });
}
