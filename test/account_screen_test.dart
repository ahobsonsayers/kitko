import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/account/account_screen.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:geocache/map/map_reference.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final foundRaw = File('test/fixtures/found_response.json').readAsStringSync();
  const profileRaw = '''
var serverParameters = {
  "user:info": {
    "username": "TestCacher",
    "isLoggedIn": true,
    "avatarUrl": null
  }
};
''';

  late List<Request> requests;
  late MapReference reference;
  Cache? shown;
  var expired = false;
  var loggedOut = false;

  setUp(() {
    requests = [];
    reference = MapReference()..centre = (lat: 51.45, lon: -2.59);
    shown = null;
    expired = false;
    loggedOut = false;
  });

  Future<void> pump(
    WidgetTester tester,
    Future<Response> Function(Request) handler,
  ) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return handler(request);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AccountScreen(
          client: client,
          mapReference: reference,
          onShowOnMap: (cache) => shown = cache,
          onSessionExpired: () => expired = true,
          onLogout: () => loggedOut = true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Request lastSearch() =>
      requests.lastWhere((request) => request.url.path.contains('/search/'));

  testWidgets('shows the profile and the found list', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response(profileRaw, 200);
      }
      return Response(foundRaw, 200);
    });

    expect(find.text('TestCacher'), findsOneWidget);
    expect(find.text('A Found Cache'), findsOneWidget);
    expect(lastSearch().url.queryParameters['fb'], 'TestCacher');
  });

  testWidgets('the segments ask for my hides and my DNFs', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response(profileRaw, 200);
      }
      return Response(foundRaw, 200);
    });

    await tester.tap(find.text('Owned'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(lastSearch().url.queryParameters['hb'], 'TestCacher');

    await tester.tap(find.text('DNF'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(lastSearch().url.queryParameters['nfb'], 'TestCacher');
  });

  testWidgets('tapping a cache opens it on the map', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response(profileRaw, 200);
      }
      return Response(foundRaw, 200);
    });

    await tester.tap(find.text('A Found Cache'));
    expect(shown?.geocode, 'GC7FND1');
  });

  testWidgets('an empty list says so', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response(profileRaw, 200);
      }
      return Response('{"total": 0, "results": []}', 200);
    });

    expect(find.text('No finds yet'), findsOneWidget);
  });

  testWidgets('logout asks first and then reports back', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response(profileRaw, 200);
      }
      return Response(foundRaw, 200);
    });

    await tester.tap(find.byTooltip('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(loggedOut, isFalse);

    await tester.tap(find.byTooltip('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(loggedOut, isTrue);
  });

  testWidgets('a profile failure can be retried', (tester) async {
    var fail = true;
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return fail ? Response('', 500) : Response(profileRaw, 200);
      }
      return Response(foundRaw, 200);
    });

    expect(find.textContaining('HTTP 500'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('TestCacher'), findsOneWidget);
  });

  testWidgets('an expired session reports back', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response('', 401);
      }
      return Response(foundRaw, 200);
    });

    expect(expired, isTrue);
  });
}
