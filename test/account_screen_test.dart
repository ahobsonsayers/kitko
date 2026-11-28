import 'dart:convert';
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
  final foundLogs = File('test/fixtures/my_logs_found.html').readAsStringSync();
  final dnfPage1 = File('test/fixtures/my_logs_dnf_page1.html')
      .readAsStringSync();
  final dnfPage2 = File('test/fixtures/my_logs_dnf_page2.html')
      .readAsStringSync();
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

  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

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
    await wait(tester);
  }

  Future<void> open(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(ListTile, label));
    await wait(tester);
  }

  Response dnfHtml(String code, String name, {int? logType}) => Response.bytes(
    utf8.encode('''
<html><body>
  <span id="ctl00_ContentBody_CacheName">$name</span>
  <span class="CoordInfoCode">$code</span>
  <span id="uxLatLon">N 51° 27.000 W 002° 35.400</span>
  ${logType == null ? '' : '<img id="ctl00_ContentBody_GeoNav_logTypeImage" src="/images/logtypes/48/$logType.png">'}
</body></html>
'''),
    200,
    headers: {'content-type': 'text/html; charset=utf-8'},
  );

  Future<Response> foundHandler(Request request) async {
    if (request.url.path.contains('serverparameters')) {
      return Response(profileRaw, 200);
    }
    if (request.url.path == '/my/logs.aspx') return Response(foundLogs, 200);
    return Response(foundRaw, 200);
  }

  Request lastSearch() =>
      requests.lastWhere((request) => request.url.path.contains('/search/'));

  testWidgets('the hub shows the profile and the three lists', (tester) async {
    await pump(tester, foundHandler);

    expect(find.text('TestCacher'), findsOneWidget);
    expect(find.text('Your caches'), findsOneWidget);
    expect(find.text('Found'), findsOneWidget);
    expect(find.text('Did Not Find (DNF)'), findsOneWidget);
    expect(find.text('Owned'), findsOneWidget);
    expect(find.text('A Found Cache'), findsNothing);
    expect(
      requests.where((request) => request.url.path.contains('/search/')),
      isEmpty,
    );
  });

  testWidgets('the rows are Found, Did Not Find (DNF), Owned top to bottom', (
    tester,
  ) async {
    await pump(tester, foundHandler);

    final found = tester.getCenter(find.widgetWithText(ListTile, 'Found'));
    final dnf = tester.getCenter(
      find.widgetWithText(ListTile, 'Did Not Find (DNF)'),
    );
    final owned = tester.getCenter(find.widgetWithText(ListTile, 'Owned'));
    expect(found.dy, lessThan(dnf.dy));
    expect(dnf.dy, lessThan(owned.dy));
  });

  testWidgets('the Found row shows the found list with its date', (
    tester,
  ) async {
    await pump(tester, foundHandler);

    await open(tester, 'Found');

    expect(find.text('A Found Cache'), findsOneWidget);
    expect(find.text('Logged 11/19/2026'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Found'), findsOneWidget);
    expect(lastSearch().url.queryParameters['fb'], 'TestCacher');
  });

  testWidgets('the Owned and DNF rows ask for my hides and my DNF logs', (
    tester,
  ) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response(profileRaw, 200);
      }
      if (request.url.path == '/my/logs.aspx') {
        return Response(dnfPage1, 200);
      }
      if (request.method == 'POST') {
        return Response(dnfPage2, 200);
      }
      if (request.url.path.startsWith('/geocache/')) {
        return switch (request.url.path) {
          '/geocache/GC100' => dnfHtml('GC100', 'First DNF', logType: 3),
          '/geocache/GC101' => dnfHtml('GC101', 'Found Later', logType: 2),
          '/geocache/GC102' => Response('', 500),
          _ => Response('', 404),
        };
      }
      return Response(foundRaw, 200);
    });

    await open(tester, 'Owned');
    expect(lastSearch().url.queryParameters['hb'], 'TestCacher');

    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await open(tester, 'Did Not Find (DNF)');

    expect(find.text('First DNF'), findsOneWidget);
    expect(find.text('Found Later'), findsNothing);
    expect(find.text('Logged 11/20/2026'), findsOneWidget);
    expect(
      requests.where((request) => request.url.path == '/my/logs.aspx'),
      isNotEmpty,
    );
    expect(
      requests.where(
        (request) => request.url.queryParameters.containsKey('nfb'),
      ),
      isEmpty,
    );
  });

  testWidgets('tapping a cache opens it on the map', (tester) async {
    await pump(tester, foundHandler);

    await open(tester, 'Found');
    await tester.tap(find.text('A Found Cache'));

    expect(shown?.geocode, 'GC7FND1');
  });

  testWidgets('the DNF page has its own empty message', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response(profileRaw, 200);
      }
      if (request.url.path == '/my/logs.aspx') {
        return Response(
          '<html><body><form id="aspnetForm"></form></body></html>',
          200,
        );
      }
      return Response(foundRaw, 200);
    });

    await open(tester, 'Did Not Find (DNF)');

    expect(find.text('No Did Not Find (DNF) logs'), findsOneWidget);
  });

  testWidgets('the hub fits a 320dp screen', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pump(tester, foundHandler);

    expect(find.text('Did Not Find (DNF)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty list says so', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.contains('serverparameters')) {
        return Response(profileRaw, 200);
      }
      return Response('{"total": 0, "results": []}', 200);
    });

    await open(tester, 'Found');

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
    expect(find.text('Your caches'), findsOneWidget);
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

  testWidgets('back from a list returns to the hub', (tester) async {
    await pump(tester, foundHandler);

    await open(tester, 'Found');
    expect(find.text('A Found Cache'), findsOneWidget);
    expect(find.byTooltip('Log out'), findsNothing);

    await tester.tap(find.byType(BackButton));
    await tester.pump();

    expect(find.text('Your caches'), findsOneWidget);
    expect(find.text('A Found Cache'), findsNothing);
    expect(find.byTooltip('Log out'), findsOneWidget);
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);
  });

  testWidgets('the hub opens an about page carrying the map credit', (
    tester,
  ) async {
    await pump(tester, foundHandler);

    await tester.tap(find.widgetWithText(ListTile, 'Credits & licences'));
    await wait(tester);

    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
  });
}
