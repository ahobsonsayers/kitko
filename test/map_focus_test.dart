import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:geocache/map/map_focus.dart';
import 'package:geocache/map/map_reference.dart';
import 'package:geocache/map/map_screen.dart';
import 'package:geocache/map/pin_popup.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';
import 'support/tile_provider.dart';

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
    WidgetTester tester,
  ) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response('{"total": 0, "results": []}', 200);
      }),
    );
    final reference = MapReference();
    final focus = MapFocusController();

    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          client: client,
          onSessionExpired: () {},
          positionLoader: () async => (lat: 51.45, lon: -2.59),
          tileProvider: NullTileProvider(),
          idleDelay: const Duration(milliseconds: 300),
          mapReference: reference,
          focus: focus,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return (focus: focus, reference: reference);
  }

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
    expect(map.mapController!.camera.zoom, closeTo(13.0, 0.01));
    expect(find.byType(PinPopup), findsNothing);
  });
}
