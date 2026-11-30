import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:geocache/map/map_reference.dart';
import 'package:geocache/search/place_search.dart';
import 'package:geocache/search/search_screen.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final searchRaw = File('test/fixtures/search_response.json')
      .readAsStringSync();
  final trackablePage = File('test/fixtures/trackable_page.html')
      .readAsStringSync();
  const codePage = '''
<html><body>
  <span id="ctl00_ContentBody_CacheName">Riverside Walk</span>
  <span class="CoordInfoCode">GC9XKQ1</span>
  <span id="uxLatLon">N 39° 51.180 W 081° 36.270</span>
  <svg><use xlink:href="/app/ui-icons/sprites/cache-types.svg#icon-2" /></svg>
</body></html>
''';

  const dnfCodePage = '''
<html><body>
  <span id="ctl00_ContentBody_CacheName">Riverside Walk</span>
  <span class="CoordInfoCode">GC9XKQ1</span>
  <span id="uxLatLon">N 39° 51.180 W 081° 36.270</span>
  <svg><use xlink:href="/app/ui-icons/sprites/cache-types.svg#icon-2" /></svg>
  <img id="ctl00_ContentBody_GeoNav_logTypeImage"
       src="/app/ui-icons/logtypes/48/3.png" />
</body></html>
''';

  late List<Request> requests;
  late MapReference reference;
  Place? shownPlace;
  Uri? opened;
  var expired = false;

  setUp(() {
    requests = [];
    reference = MapReference()..centre = (lat: 51.45, lon: -2.59);
    shownPlace = null;
    opened = null;
    expired = false;
  });

  Future<void> pump(
    WidgetTester tester, {
    Future<Response> Function(Request)? site,
    Future<Response> Function(Request)? osm,
    Future<bool> Function(Uri)? openUrl,
  }) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        if (site != null) return site(request);
        return Response('{"total": 0, "results": []}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SearchScreen(
          client: client,
          mapReference: reference,
          onShowOnMap: (_) {},
          onShowPlace: (place) => shownPlace = place,
          onSessionExpired: () => expired = true,
          placeSearch: PlaceSearch(
            client: MockClient(osm ?? (_) async => Response('[]', 200)),
          ),
          openUrl:
              openUrl ??
              (uri) async {
                opened = uri;
                return true;
              },
        ),
      ),
    );
  }

  Future<void> searchFor(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Map<String, Object> placeJson(
    String name, {
    String lat = '51.45',
    String lon = '-2.59',
  }) => {
    'name': name,
    'display_name': '$name, Somewhere',
    'lat': lat,
    'lon': lon,
  };

  testWidgets('the hint names a GC code as soon as GC is typed', (
    tester,
  ) async {
    await pump(tester);

    await tester.enterText(find.byType(TextField), 'GC');
    await tester.pump();
    expect(find.text('GC code'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'TB');
    await tester.pump();
    expect(find.text('Trackable code'), findsOneWidget);
  });

  testWidgets('the empty search teaches once', (tester) async {
    await pump(tester);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, 'Place, GC or TB code');
    expect(field.decoration?.helperText, isNull);
    expect(find.text('Place, GC or TB code'), findsOneWidget);
    expect(find.text('Search geocaching.com'), findsOneWidget);
    expect(
      find.text('A place, a cache code (GC…) or a trackable code (TB…).'),
      findsOneWidget,
    );
    expect(find.text('Results open on the map.'), findsOneWidget);
    expect(
      find.text('Place, GC code (cache) or TB code (trackable)'),
      findsNothing,
    );
  });

  testWidgets('the hint says Place while typing a name', (tester) async {
    await pump(tester);

    await tester.enterText(find.byType(TextField), 'Bristol');
    await tester.pump();

    expect(find.text('Place'), findsOneWidget);
  });

  testWidgets('a plain name searches places only and opens the map there', (
    tester,
  ) async {
    await pump(
      tester,
      osm: (_) async => Response(
        jsonEncode([
          placeJson('Bristol', lat: '51.4538022', lon: '-2.5972985'),
        ]),
        200,
      ),
    );

    await searchFor(tester, 'Bristol');

    expect(
      requests.any((request) => request.url.path.contains('/search/')),
      isFalse,
    );
    final row = find.widgetWithText(ListTile, 'Bristol');
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byIcon(PhosphorIconsFill.mapPin)),
      findsOneWidget,
      reason: 'a place is content: Phosphor, like the cache glyphs',
    );

    await tester.tap(row);
    expect(shownPlace!.lat, 51.4538022);
  });

  testWidgets('a GC code shows the cache and still offers places', (
    tester,
  ) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response.bytes(utf8.encode(codePage), 200);
        }
        if (request.url.path.contains('/search/')) {
          return Response(searchRaw, 200);
        }
        return Response('', 404);
      },
      osm: (_) async => Response(jsonEncode([placeJson('Clifton')]), 200),
    );

    await searchFor(tester, 'GC9XKQ1');

    expect(find.text('Caches'), findsOneWidget);
    expect(find.text('Places'), findsOneWidget);
    expect(find.text('Riverside Walk'), findsOneWidget);
    expect(find.text('Clifton'), findsOneWidget);
  });

  testWidgets('a result row carries the DNF face', (tester) async {
    await pump(
      tester,
      site: (_) async => Response.bytes(utf8.encode(dnfCodePage), 200),
    );

    await searchFor(tester, 'GC9XKQ1');

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('search-GC9XKQ1')),
        matching: find.byIcon(PhosphorIconsFill.smileySad),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a TB code shows details and opens the site', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.contains('/track/details.aspx')) {
          return Response(trackablePage, 200);
        }
        return Response('{"total": 0, "results": []}', 200);
      },
    );

    await searchFor(tester, 'TB7VEQH');

    expect(find.text('Test Bug'), findsOneWidget);
    expect(find.textContaining('OwnerName'), findsOneWidget);
    final row = find.byKey(const ValueKey('search-trackable-TB7VEQH'));
    expect(
      tester.widget(row),
      isA<ListTile>(),
      reason: 'trackables use the same row as caches and places',
    );
    expect(
      find.descendant(of: row, matching: find.byIcon(PhosphorIconsFill.tag)),
      findsOneWidget,
      reason: 'content icons are Phosphor, like the cache glyphs',
    );

    await tester.tap(find.byKey(const ValueKey('search-trackable-TB7VEQH')));
    await tester.pump();

    expect(
      opened.toString(),
      'https://www.geocaching.com/track/details.aspx?tracker=TB7VEQH',
    );
  });

  testWidgets('an unknown code is reported and places still show', (
    tester,
  ) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response('not found', 404);
        }
        return Response('', 500);
      },
      osm: (_) async => Response(jsonEncode([placeJson('Bristol')]), 200),
    );

    await searchFor(tester, 'GC9XKQ1');

    expect(find.textContaining('No cache with code GC9XKQ1'), findsOneWidget);
    expect(find.text('Bristol'), findsOneWidget);
  });

  testWidgets('a place failure leaves the cache section', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response.bytes(utf8.encode(codePage), 200);
        }
        if (request.url.path.contains('/search/')) {
          return Response(searchRaw, 200);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('busy', 500),
    );

    await searchFor(tester, 'GC9XKQ1');

    expect(find.text('Riverside Walk'), findsOneWidget);
    expect(find.textContaining('place search failed'), findsOneWidget);
    expect(
      find.byType(FilledButton),
      findsNothing,
      reason: 'a Retry inside a row is a text button, like every other row',
    );
  });

  testWidgets('no results says so, and what to change', (tester) async {
    await pump(tester);

    await searchFor(tester, 'zzz');

    expect(find.text('No results'), findsOneWidget);
    expect(find.textContaining('Nothing matched'), findsOneWidget);
  });

  testWidgets('the no-results line names the term that was searched', (
    tester,
  ) async {
    await pump(tester);

    await searchFor(tester, 'zzz');
    expect(find.textContaining('“zzz”'), findsOneWidget);

    // Typing does not search: the line must keep describing the last search.
    await tester.enterText(find.byType(TextField), 'London');
    await tester.pump();

    expect(find.textContaining('“zzz”'), findsOneWidget);
    expect(find.textContaining('“London”'), findsNothing);
  });

  testWidgets('an expired session reports back', (tester) async {
    await pump(tester, site: (_) async => Response('', 401));

    await searchFor(tester, 'GC9XKQ1');

    expect(expired, isTrue);
  });

  testWidgets('only the latest search is shown', (tester) async {
    final bristol = Completer<Response>();
    final norwich = Completer<Response>();
    await pump(
      tester,
      osm: (request) => request.url.queryParameters['q'] == 'Bristol'
          ? bristol.future
          : norwich.future,
    );

    await tester.enterText(find.byType(TextField), 'Bristol');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'Norwich');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();

    norwich.complete(Response(jsonEncode([placeJson('Norwich')]), 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.widgetWithText(ListTile, 'Norwich'), findsOneWidget);

    bristol.complete(Response(jsonEncode([placeJson('Bristol')]), 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.widgetWithText(ListTile, 'Norwich'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Bristol'), findsNothing);
  });

  testWidgets('a trackable failure is reported', (tester) async {
    await pump(tester, site: (_) async => Response('', 500));

    await searchFor(tester, 'TB7VEQH');

    expect(find.textContaining('HTTP 500'), findsOneWidget);
  });

  testWidgets('a browser that fails is reported', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.contains('/track/details.aspx')) {
          return Response(trackablePage, 200);
        }
        return Response('{"total": 0, "results": []}', 200);
      },
      openUrl: (_) async => throw Exception('no browser'),
    );

    await searchFor(tester, 'TB7VEQH');
    await tester.tap(find.byKey(const ValueKey('search-trackable-TB7VEQH')));
    await tester.pump();

    expect(find.text('Could not open geocaching.com'), findsOneWidget);
  });

  testWidgets('a browser that refuses is reported', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.contains('/track/details.aspx')) {
          return Response(trackablePage, 200);
        }
        return Response('{"total": 0, "results": []}', 200);
      },
      openUrl: (_) async => false,
    );

    await searchFor(tester, 'TB7VEQH');
    await tester.tap(find.byKey(const ValueKey('search-trackable-TB7VEQH')));
    await tester.pump();

    expect(find.text('Could not open geocaching.com'), findsOneWidget);
  });

  testWidgets('an incomplete code searches places only', (tester) async {
    await pump(
      tester,
      osm: (_) async => Response(jsonEncode([placeJson('Somewhere')]), 200),
    );

    await searchFor(tester, 'GC123456');

    expect(
      requests.any((request) => request.url.path.contains('/search/')),
      isFalse,
    );
    expect(
      requests.any((request) => request.url.path.startsWith('/geocache/')),
      isFalse,
    );
    expect(find.text('Somewhere'), findsOneWidget);
  });
}
