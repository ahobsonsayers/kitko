import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:kitko/home_shell.dart';
import 'package:kitko/map/pin_popup.dart';
import 'package:kitko/search/place_search.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final searchRaw = File('test/fixtures/search_response.json')
      .readAsStringSync();
  const codePage = '''
<html><body>
  <span id="ctl00_ContentBody_CacheName">Riverside Walk</span>
  <span class="CoordInfoCode">GC9XKQ1</span>
  <span id="uxLatLon">N 39° 51.180 W 081° 36.270</span>
  <svg><use xlink:href="/app/ui-icons/sprites/cache-types.svg#icon-2" /></svg>
</body></html>
''';
  final foundRaw = File('test/fixtures/found_response.json').readAsStringSync();
  final foundLogs = File('test/fixtures/my_logs_found.html').readAsStringSync();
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
  var loggedOut = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests = [];
    loggedOut = false;
  });

  MockClient http() => MockClient((request) async {
    requests.add(request);
    if (request.url.path.contains('oauth/token')) return tokenResponse();
    if (request.url.path.contains('serverparameters')) {
      return Response(profileRaw, 200);
    }
    if (request.url.path == '/geocache/GC9XKQ1') {
      return Response.bytes(utf8.encode(codePage), 200);
    }
    if (request.url.path == '/my/logs.aspx') {
      return Response(foundLogs, 200);
    }
    final query = request.url.queryParameters;
    final userList = query.containsKey('fb') || query.containsKey('hb');
    return Response(userList ? foundRaw : searchRaw, 200);
  });

  Future<void> pump(WidgetTester tester) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(session, client: http());
    await tester.pumpWidget(
      MaterialApp(
        home: HomeShell(
          client: client,
          onSessionExpired: () {},
          onLogout: () => loggedOut = true,
          onThemeModeChanged: (_) {},
          positionStream: () =>
              Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
          mapLayer: const SizedBox.shrink(),
          placeSearch: PlaceSearch(
            client: MockClient(
              (_) async => Response(
                jsonEncode({
                  'features': [
                    {
                      'geometry': {
                        'coordinates': [-2.5972985, 51.4538022],
                      },
                      'properties': {
                        'name': 'Bristol',
                        'county': 'City of Bristol',
                        'state': 'England',
                        'country': 'United Kingdom',
                      },
                    },
                  ],
                }),
                200,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  List<Request> searchRequests() => requests
      .where((request) => request.url.path.contains('/search/'))
      .toList();

  testWidgets('opens on the map with the three destinations', (tester) async {
    await pump(tester);

    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    final destinations = find.byType(NavigationBar);
    expect(bar.selectedIndex, 1);
    expect(
      find.descendant(of: destinations, matching: find.text('Search')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: destinations, matching: find.text('Map')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: destinations, matching: find.text('Account')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets('bottom navigation bar is 72 dp tall', (tester) async {
    await pump(tester);

    expect(tester.getRect(find.byType(NavigationBar)).height, 72);
  });

  testWidgets('navigation labels fit inside the bar at 1.3x text scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester);

    final barFinder = find.byType(NavigationBar);
    final bar = tester.getRect(barFinder);
    for (final label in ['Search', 'Map', 'Account']) {
      final rect = tester.getRect(
        find.descendant(of: barFinder, matching: find.text(label)),
      );
      expect(rect.top, greaterThanOrEqualTo(bar.top));
      expect(rect.bottom, lessThanOrEqualTo(bar.bottom));
    }
  });

  testWidgets('a place result opens the map there', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Search'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Bristol');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.widgetWithText(ListTile, 'Bristol'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, 1);
    expect(find.byType(PinPopup), findsNothing);
  });

  testWidgets('a coordinate card opens the map with a red pin at zoom 16', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Search'));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('search-coordinate-shortcut')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('lat-degrees')), '53');
    await tester.enterText(find.byKey(const ValueKey('lat-minutes')), '20');
    await tester.enterText(find.byKey(const ValueKey('lat-decimals')), '930');
    await tester.enterText(find.byKey(const ValueKey('lon-degrees')), '2');
    await tester.enterText(find.byKey(const ValueKey('lon-minutes')), '37');
    await tester.enterText(find.byKey(const ValueKey('lon-decimals')), '561');
    await tester.tap(find.byKey(const ValueKey('coordinate-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    expect(find.byKey(const ValueKey('coordinate-pin-layer')), findsOneWidget);
    expect(find.byType(PinPopup), findsNothing);
  });

  testWidgets('a code card opens the cache on the map', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Search'));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('search-code-shortcut')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('code-field')), 'GC9XKQ1');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    expect(find.byType(PinPopup), findsOneWidget);
    expect(find.text('Riverside Walk'), findsOneWidget);
  });

  testWidgets('a found cache not on the map is added and shown', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text('Account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('TestCacher'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, 'Found'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('A Found Cache'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(PinPopup), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-selected-GC7FND1')), findsOneWidget);
  });

  testWidgets('back closes the list, then the hub, then returns to the map', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text('Account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(ListTile, 'Found'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Your caches'), findsOneWidget);
    expect(find.text('A Found Cache'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });

  testWidgets('re-tapping Account closes the open list', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(ListTile, 'Found'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();

    expect(find.text('Your caches'), findsOneWidget);
    expect(find.text('A Found Cache'), findsNothing);
  });

  testWidgets('a list stays open across a trip to the map', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(ListTile, 'Found'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final searchesBefore = searchRequests().length;

    await tester.tap(find.text('Map'));
    await tester.pump();
    await tester.tap(find.text('Account'));
    await tester.pump();

    expect(find.widgetWithText(AppBar, 'Found'), findsOneWidget);
    expect(find.text('A Found Cache'), findsOneWidget);
    expect(searchRequests().length, searchesBefore);
  });

  testWidgets('logout from the account tab reports back', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(loggedOut, isTrue);
  });

  testWidgets('the map keeps its pins when tabs change', (tester) async {
    await pump(tester);
    final searchesBefore = searchRequests().length;

    await tester.tap(find.text('Search'));
    await tester.pump();
    await tester.tap(find.text('Map'));
    await tester.pump();

    expect(searchRequests().length, searchesBefore);
    expect(find.byKey(const ValueKey('pin-GC9XKQ1')), findsOneWidget);
  });
}
