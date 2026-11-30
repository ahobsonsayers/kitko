import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:geocache/auth/welcome_screen.dart';
import 'package:geocache/main.dart';
import 'package:geocache/map/cache_pin.dart';
import 'package:geocache/map/map_screen.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

import 'support/fake_view_store.dart';
import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';
import 'support/tile_provider.dart';

void main() {
  testWidgets('app boots to the map and renders pins for a stored session', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});

    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse();
        }
        return Response(_fixtureCacheBody, 200);
      }),
    );

    await tester.pumpWidget(
      GeocacheApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionLoader: () async => (lat: 51.45, lon: -2.59),
        tileProvider: NullTileProvider(),
      ),
    );
    // Let the app shell and the map mount before the debounce window.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('pin-GCZ1APP')), findsOneWidget);
  });

  testWidgets('session expiry routes to login; re-login returns to the map', (
    tester,
  ) async {
    var searchStatus = 401;
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'dead'});

    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse();
        }
        return Response(_fixtureCacheBody, searchStatus);
      }),
    );

    await tester.pumpWidget(
      GeocacheApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionLoader: () async => (lat: 51.45, lon: -2.59),
        tileProvider: NullTileProvider(),
        loginBuilder: (context, _, onLoggedIn) =>
            TextButton(onPressed: onLoggedIn, child: const Text('STUB-LOGIN')),
      ),
    );
    // Let the app shell and the map mount before the debounce window.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    // Map tried to load with a dead session → welcome, then login.
    expect(find.text('Log in to Geocaching'), findsOneWidget);
    await tester.tap(find.text('Log in to Geocaching'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('STUB-LOGIN'), findsOneWidget);
    expect(gateway.data['gc_session_cookies'] ?? '', isEmpty);

    searchStatus = 200;
    await tester.tap(find.text('STUB-LOGIN'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('STUB-LOGIN'), findsNothing);
    expect(find.byKey(const ValueKey('pin-GCZ1APP')), findsOneWidget);
  });

  testWidgets('with no session the app shows the welcome screen first', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final client = GeocachingClient(
      SessionStore(gateway),
      client: MockClient((request) async => Response('', 200)),
    );

    await tester.pumpWidget(
      GeocacheApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionLoader: () async => (lat: 51.45, lon: -2.59),
        tileProvider: NullTileProvider(),
        loginBuilder: (context, _, onLoggedIn) =>
            TextButton(onPressed: onLoggedIn, child: const Text('STUB-LOGIN')),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Log in to Geocaching'), findsOneWidget);
    expect(find.byType(MapScreen), findsNothing);
  });

  testWidgets('a failing session read lands on the welcome screen', (
    tester,
  ) async {
    final gateway = FailingSecureStorage();

    await tester.pumpWidget(
      GeocacheApp(
        sessionGateway: gateway,
        clientBuilder: (session) => GeocachingClient(
          session,
          client: MockClient((request) async => Response('', 200)),
        ),
        positionLoader: () async => (lat: 51.45, lon: -2.59),
        tileProvider: NullTileProvider(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Log in to Geocaching'), findsOneWidget);
  });

  testWidgets('a session read that never answers lands on the welcome screen', (
    tester,
  ) async {
    final gateway = NeverCompletingSecureStorage();

    await tester.pumpWidget(
      GeocacheApp(
        sessionGateway: gateway,
        clientBuilder: (session) => GeocachingClient(
          session,
          client: MockClient((request) async => Response('', 200)),
        ),
        positionLoader: () async => (lat: 51.45, lon: -2.59),
        tileProvider: NullTileProvider(),
      ),
    );
    await tester.pump();

    // The read is still pending: the boot screen spins.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // The read is bounded: past the timeout there is no session.
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Log in to Geocaching'), findsOneWidget);
  });

  testWidgets('a stored view opens the map there before a fix', (tester) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse();
        }
        return Response(_fixtureCacheBody, 200);
      }),
    );

    await tester.pumpWidget(
      GeocacheApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        // A fix that never arrives must not move the map off the stored view.
        positionLoader: () => Completer<({double lat, double lon})>().future,
        tileProvider: NullTileProvider(),
        viewStore: FakeViewStore((lat: 48.86, lon: 2.35)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.initialCenter, const LatLng(48.86, 2.35));
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the scheme is seeded from the map green, not Flutter violet', (
    tester,
  ) async {
    await tester.pumpWidget(
      GeocacheApp(sessionGateway: InMemorySecureStorage()),
    );
    await tester.pump();

    final theme = Theme.of(tester.element(find.byType(WelcomeScreen)))
        .colorScheme;
    expect(theme.primary, isNot(const Color(0xFF6750A4)));
    expect(
      theme.primary,
      ColorScheme.fromSeed(seedColor: const Color(0xFF388E3C)).primary,
    );
  });

  testWidgets('the welcome hero is the app pin and the joke stays', (
    tester,
  ) async {
    await tester.pumpWidget(
      GeocacheApp(sessionGateway: InMemorySecureStorage()),
    );
    await tester.pump();

    expect(find.byType(PinMark), findsOneWidget);
    expect(find.byIcon(Icons.travel_explore), findsNothing);
    expect(find.text('Gotta\u2019 Cache \u2019em All!'), findsOneWidget);
    expect(find.text('Geocache'), findsOneWidget);
  });
}

const _fixtureCacheBody = '''
{
  "total": 1,
  "results": [
    {
      "code": "GCZ1APP",
      "name": "Wiring Test Cache",
      "geocacheType": 2,
      "premiumOnly": false,
      "postedCoordinates": {"latitude": 51.45, "longitude": -2.59}
    }
  ]
}
''';
