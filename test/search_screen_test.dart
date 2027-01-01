import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:kitko/map/map_reference.dart';
import 'package:kitko/search/place_search.dart';
import 'package:kitko/search/search_history_store.dart';
import 'package:kitko/search/search_screen.dart';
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
    SearchHistoryStore? historyStore,
    void Function(Cache)? onShowOnMap,
    bool premium = true,
  }) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        if (request.url.path.contains('serverparameters')) {
          return Response(
            jsonEncode({
              'user:info': {
                'isLoggedIn': true,
                'username': 'Cacher',
                'userType': premium ? 'Premium' : 'Basic',
              },
            }),
            200,
          );
        }
        if (site != null) return site(request);
        return Response('{"total": 0, "results": []}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SearchScreen(
          client: client,
          mapReference: reference,
          onShowOnMap: onShowOnMap ?? (_) {},
          onShowPlace: (place) => shownPlace = place,
          onSessionExpired: () => expired = true,
          placeSearch: PlaceSearch(
            client: MockClient(
              osm ?? (_) async => Response('{"features": []}', 200),
            ),
          ),
          openUrl:
              openUrl ??
              (uri) async {
                opened = uri;
                return true;
              },
          historyStore: historyStore ?? _MemoryHistoryStore(),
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

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
  }

  Future<void> liveSearch(WidgetTester tester, String text) async {
    await type(tester, text);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Finder recent(String term) => find.byKey(ValueKey('search-recent-$term'));

  const localNameNote =
      'Cache name search only covers caches within 25 km of the map centre';
  Finder cachesMore() => find.byKey(const ValueKey('search-caches-more'));
  Finder placesMore() => find.byKey(const ValueKey('search-places-more'));

  void useTallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> tapLoadMore(WidgetTester tester, Finder button) async {
    await tester.dragUntilVisible(
      button,
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.tap(button);
    await tester.pump();
    await tester.pump();
  }

  Map<String, Object> placeJson(
    String name, {
    String lat = '51.45',
    String lon = '-2.59',
  }) => {
    'geometry': {
      'type': 'Point',
      'coordinates': [double.parse(lon), double.parse(lat)],
    },
    'properties': {
      'name': name,
      'city': name,
      'county': 'Somewhere',
      'state': 'England',
      'country': 'United Kingdom',
    },
  };

  Response placeResponse(String name) => Response(
    jsonEncode({
      'features': [placeJson(name)],
    }),
    200,
  );

  Map<String, Object> cacheJson(
    String code,
    String name, {
    bool premium = false,
    bool coordinates = true,
  }) => {
    'code': code,
    'name': name,
    'geocacheType': 2,
    if (coordinates)
      'postedCoordinates': {'latitude': 51.45, 'longitude': -2.59},
    if (premium) 'premiumOnly': true,
  };

  Response cacheResponse(List<Map<String, Object>> rows, {int? total}) =>
      Response(
        jsonEncode({'total': total ?? rows.length, 'results': rows}),
        200,
      );

  List<Map<String, Object>> cacheRows(int start, int count) => [
    for (var i = start; i < start + count; i++)
      cacheJson('GC${i.toString().padLeft(4, '0')}', 'Cache $i'),
  ];

  testWidgets('the empty search teaches once', (tester) async {
    await pump(tester);
    await tester.pump();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, 'Cache name, place, GC or TB code');
    expect(field.decoration?.helperText, isNull);
    expect(find.text('Cache name, place, GC or TB code'), findsOneWidget);
    expect(find.text('Search geocaching.com'), findsOneWidget);
    expect(find.text('A cache name, a place,'), findsOneWidget);
    expect(find.text('a GC code or a TB code.'), findsOneWidget);
    expect(find.text('Results open on the map.'), findsNothing);
    expect(find.text('Recent searches'), findsNothing);
    expect(
      find.text('Place, GC code (cache) or TB code (trackable)'),
      findsNothing,
    );
  });

  testWidgets('a plain name searches places and cache names', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([cacheJson('GCHURCH', 'Church Micro')]);
        }
        return Response('', 404);
      },
      osm: (_) async => Response(
        jsonEncode({
          'features': [
            placeJson('Bristol', lat: '51.4538022', lon: '-2.5972985'),
          ],
        }),
        200,
      ),
    );

    await searchFor(tester, 'Bristol');

    final nameReq = requests.firstWhere(
      (request) => request.url.queryParameters.containsKey('cn'),
    );
    expect(nameReq.url.queryParameters, {
      'origin': '51.45,-2.59',
      'dorigin': '51.45,-2.59',
      'cn': 'Bristol',
      'take': '50',
      'skip': '0',
      'sort': 'distance',
      'asc': 'true',
      'app': 'kitko',
    });
    expect(find.text(localNameNote), findsNothing);
    expect(find.text('Church Micro'), findsOneWidget);
    final row = find.widgetWithText(ListTile, 'Bristol');
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byIcon(PhosphorIconsFill.mapPin)),
      findsOneWidget,
      reason: 'a place is content: Phosphor, like the cache glyphs',
    );
    expect(
      tester.getTopLeft(find.text('Caches')).dy,
      lessThan(tester.getTopLeft(find.text('Places')).dy),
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
      osm: (_) async => Response(
        jsonEncode({
          'features': [placeJson('Clifton')],
        }),
        200,
      ),
    );

    await searchFor(tester, 'GC9XKQ1');

    expect(find.text('Caches'), findsOneWidget);
    expect(find.text('Places'), findsOneWidget);
    expect(find.text('Riverside Walk'), findsOneWidget);
    expect(find.text('Clifton'), findsOneWidget);
    expect(
      requests.where(
        (request) => request.url.queryParameters.containsKey('cn'),
      ),
      isEmpty,
    );
  });

  testWidgets('a Basic account is told the cache is Premium only', (
    tester,
  ) async {
    const lockedPage = '''
<html><body>
  <div class="illustration lock-icon"></div>
  <h1 class="heading-3">Members Only</h1>
  <span class="span__gccode">GC9XKQ2</span>
</body></html>
''';
    await pump(
      tester,
      premium: false,
      site: (request) async => Response.bytes(utf8.encode(lockedPage), 200),
    );

    await searchFor(tester, 'GC9XKQ2');

    expect(find.text('Members Only'), findsOneWidget);
    expect(find.text('Premium only'), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.lock), findsOneWidget);
  });

  testWidgets('a Premium account sees the crown on a Premium cache', (
    tester,
  ) async {
    const page = '''
<html><body>
  <p class="Warning NoBottomSpacing">This cache is for Premium members only.</p>
  <h1 class="heading-3">Members Only</h1>
  <span class="CoordInfoCode">GC9XKQ2</span>
  <span id="uxLatLon">N 51° 27.000 W 002° 35.400</span>
</body></html>
''';
    await pump(
      tester,
      site: (request) async => Response.bytes(utf8.encode(page), 200),
    );

    await searchFor(tester, 'GC9XKQ2');

    expect(find.byIcon(PhosphorIconsFill.crown), findsOneWidget);
    expect(find.text('Premium'), findsOneWidget);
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
      osm: (_) async => Response(
        jsonEncode({
          'features': [placeJson('Bristol')],
        }),
        200,
      ),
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

    // The line must keep describing the last search until a new one runs.
    await tester.enterText(find.byType(TextField), 'London');
    await tester.pump();

    expect(find.textContaining('“zzz”'), findsOneWidget);
    expect(find.textContaining('“London”'), findsNothing);
  });

  for (final (kind, query) in [
    ('GC code', 'GC9XKQ1'),
    ('name search', 'church'),
  ]) {
    testWidgets('an expired session from $kind reports back', (tester) async {
      await pump(tester, site: (_) async => Response('', 401));

      await searchFor(tester, query);

      expect(expired, isTrue);
      expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);
    });
  }

  for (final (kind, query, path) in [
    ('GC code', 'GC9XKQ1', '/geocache/'),
    ('name search', 'church', '/api/proxy/web/search/v2'),
    ('trackable', 'TB7VEQH', '/track/details.aspx'),
  ]) {
    testWidgets('an expired $kind reply after closing is ignored', (
      tester,
    ) async {
      final pending = Completer<Response>();
      await pump(
        tester,
        site: (request) {
          if (request.url.path.startsWith(path)) return pending.future;
          if (request.url.path == '/api/proxy/web/search/v2') {
            return Future.value(Response('{"total": 0, "results": []}', 200));
          }
          return Future.value(Response('', 404));
        },
      );

      await searchFor(tester, query);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(Response('', 401));
      await tester.pump();

      expect(expired, isFalse);
    });
  }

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

    norwich.complete(
      Response(
        jsonEncode({
          'features': [placeJson('Norwich')],
        }),
        200,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.widgetWithText(ListTile, 'Norwich'), findsOneWidget);

    bristol.complete(
      Response(
        jsonEncode({
          'features': [placeJson('Bristol')],
        }),
        200,
      ),
    );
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

  for (final (name, openUrl) in <(String, Future<bool> Function(Uri))>[
    ('fails', (_) async => throw Exception('no browser')),
    ('refuses', (_) async => false),
  ]) {
    testWidgets('a browser that $name is reported', (tester) async {
      await pump(
        tester,
        site: (request) async {
          if (request.url.path.contains('/track/details.aspx')) {
            return Response(trackablePage, 200);
          }
          return Response('{"total": 0, "results": []}', 200);
        },
        openUrl: openUrl,
      );

      await searchFor(tester, 'TB7VEQH');
      await tester.tap(find.byKey(const ValueKey('search-trackable-TB7VEQH')));
      await tester.pump();

      expect(find.text('Could not open geocaching.com'), findsOneWidget);
    });
  }

  testWidgets('a malformed GC-looking query is treated as plain text', (
    tester,
  ) async {
    await pump(
      tester,
      osm: (_) async => Response(
        jsonEncode({
          'features': [placeJson('Somewhere')],
        }),
        200,
      ),
    );

    await searchFor(tester, 'GC123456');

    expect(
      requests.where(
        (request) => request.url.queryParameters['cn'] == 'GC123456',
      ),
      hasLength(1),
    );
    expect(
      requests.any((request) => request.url.path.startsWith('/geocache/')),
      isFalse,
    );
    expect(find.text('Somewhere'), findsOneWidget);
  });

  testWidgets('tap a name result opens the map and saves the term', (
    tester,
  ) async {
    Cache? tapped;
    final store = _MemoryHistoryStore();
    await pump(
      tester,
      historyStore: store,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([cacheJson('GCHURCH', 'Church Micro')]);
        }
        return Response('', 404);
      },
      onShowOnMap: (cache) => tapped = cache,
    );

    await liveSearch(tester, 'church');
    expect(store.terms, isEmpty);
    await tester.tap(find.byKey(const ValueKey('search-GCHURCH')));
    await tester.pump();

    expect(tapped?.geocode, 'GCHURCH');
    expect(store.terms, ['church']);
  });

  testWidgets('a name search failure shows a notice and keeps places', (
    tester,
  ) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return Response('', 500);
        }
        return Response('', 404);
      },
      osm: (_) async => placeResponse('Bristol'),
    );

    await searchFor(tester, 'church');

    expect(find.textContaining('HTTP 500'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Bristol'), findsOneWidget);
  });

  testWidgets('no map centre skips name search with a notice', (tester) async {
    await pump(tester, osm: (_) async => placeResponse('Bristol'));
    reference.centre = null;

    await searchFor(tester, 'church');

    expect(
      requests.where(
        (request) => request.url.queryParameters.containsKey('cn'),
      ),
      isEmpty,
    );
    expect(
      find.text('Open the map first to search cache names'),
      findsOneWidget,
    );
    expect(find.widgetWithText(ListTile, 'Bristol'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);
  });

  testWidgets('a Premium row without coordinates still lists and opens', (
    tester,
  ) async {
    Cache? tapped;
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([
            cacheJson('GCPREM', 'Locked', premium: true, coordinates: false),
          ]);
        }
        return Response('', 404);
      },
      onShowOnMap: (cache) => tapped = cache,
    );

    await searchFor(tester, 'locked');
    expect(find.text('Locked'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('search-GCPREM')));
    await tester.pump();

    expect(tapped?.hasCoordinates, isFalse);
  });

  testWidgets('only the latest name search is shown', (tester) async {
    final bristol = Completer<Response>();
    final norwich = Completer<Response>();
    await pump(
      tester,
      site: (request) {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Future.value(Response('', 404));
        }
        return request.url.queryParameters['cn'] == 'Bristol'
            ? bristol.future
            : norwich.future;
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await tester.enterText(find.byType(TextField), 'Bristol');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Norwich');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();

    norwich.complete(cacheResponse([cacheJson('GCNOR', 'Norwich Church')]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Norwich Church'), findsOneWidget);

    bristol.complete(cacheResponse([cacheJson('GCBRI', 'Bristol Church')]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Norwich Church'), findsOneWidget);
    expect(find.text('Bristol Church'), findsNothing);
  });

  testWidgets('live name search starts at three characters after 600 ms', (
    tester,
  ) async {
    final nameSearches = <String>[];
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          final cn = request.url.queryParameters['cn'];
          if (cn != null) nameSearches.add(cn);
          return Response('{"total": 0, "results": []}', 200);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await type(tester, 'Br');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(nameSearches, isEmpty);

    await type(tester, 'Bri');
    await tester.pump(const Duration(milliseconds: 599));
    expect(nameSearches, isEmpty);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(nameSearches, ['Bri']);
  });

  testWidgets('five caches show first and Load more reveals the rest', (
    tester,
  ) async {
    useTallScreen(tester);
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse(cacheRows(0, 8), total: 8);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'church');

    for (var i = 0; i < 5; i++) {
      expect(find.byKey(ValueKey('search-GC000$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('search-GC0005')), findsNothing);
    expect(cachesMore(), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pump();
    expect(
      requests.where(
        (request) =>
            request.url.path == '/api/proxy/web/search/v2' &&
            request.url.queryParameters['skip'] != '0',
      ),
      isEmpty,
      reason: 'scrolling never loads another name page',
    );

    await tapLoadMore(tester, cachesMore());
    expect(cachesMore(), findsNothing);
    expect(find.byKey(const ValueKey('search-GC0005')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-GC0007')), findsOneWidget);
    expect(
      requests.where(
        (request) =>
            request.url.path == '/api/proxy/web/search/v2' &&
            request.url.queryParameters['skip'] != '0',
      ),
      isEmpty,
    );
  });

  testWidgets('five places show first and Load more reveals more', (
    tester,
  ) async {
    useTallScreen(tester);
    final osmRequests = <Request>[];
    await pump(
      tester,
      osm: (request) async {
        osmRequests.add(request);
        return Response(
          jsonEncode({
            'features': [
              for (var i = 0; i < 8; i++)
                placeJson('Place $i', lat: '51.4$i', lon: '-2.5$i'),
            ],
          }),
          200,
        );
      },
    );

    await searchFor(tester, 'church');

    expect(osmRequests.single.url.queryParameters['limit'], '20');
    for (var i = 0; i < 5; i++) {
      expect(find.text('Place $i'), findsOneWidget);
    }
    expect(find.text('Place 5'), findsNothing);
    expect(placesMore(), findsOneWidget);

    await tapLoadMore(tester, placesMore());
    expect(placesMore(), findsNothing);
    expect(find.text('Place 5'), findsOneWidget);
    expect(find.text('Place 7'), findsOneWidget);
    expect(osmRequests, hasLength(1));
  });

  testWidgets('Load more fetches the next name page when loaded rows run out', (
    tester,
  ) async {
    useTallScreen(tester);
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          final skip = int.parse(request.url.queryParameters['skip']!);
          if (skip == 0) return cacheResponse(cacheRows(0, 5), total: 8);
          if (skip == 5) return cacheResponse(cacheRows(5, 3), total: 8);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'church');
    expect(find.text('Cache 5'), findsNothing);

    await tapLoadMore(tester, cachesMore());

    final pageReq = requests.firstWhere(
      (request) =>
          request.url.path == '/api/proxy/web/search/v2' &&
          request.url.queryParameters['skip'] == '5',
    );
    expect(pageReq.url.queryParameters, {
      'origin': '51.45,-2.59',
      'dorigin': '51.45,-2.59',
      'cn': 'church',
      'take': '50',
      'skip': '5',
      'sort': 'distance',
      'asc': 'true',
      'app': 'kitko',
    });
    expect(cachesMore(), findsNothing);
    expect(find.text('Cache 5'), findsOneWidget);
    expect(find.text('Cache 7'), findsOneWidget);
  });

  testWidgets(
    'a page reply that repeats a geocode does not duplicate the row',
    (tester) async {
      useTallScreen(tester);
      await pump(
        tester,
        site: (request) async {
          if (request.url.path == '/api/proxy/web/search/v2') {
            final skip = int.parse(request.url.queryParameters['skip']!);
            if (skip == 0) return cacheResponse(cacheRows(0, 5), total: 6);
            if (skip == 5) {
              return cacheResponse([
                cacheJson('GC0004', 'Cache 4'),
                cacheJson('GC0005', 'Cache 5'),
              ], total: 6);
            }
          }
          return Response('', 404);
        },
        osm: (_) async => Response('{"features": []}', 200),
      );

      await searchFor(tester, 'church');
      await tapLoadMore(tester, cachesMore());

      expect(find.text('Cache 4'), findsOneWidget);
      expect(find.text('Cache 5'), findsOneWidget);
    },
  );

  testWidgets('paging stops at the site total', (tester) async {
    useTallScreen(tester);
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse(cacheRows(0, 5), total: 5);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'church');

    expect(cachesMore(), findsNothing);
    expect(
      requests.where(
        (request) =>
            request.url.path == '/api/proxy/web/search/v2' &&
            request.url.queryParameters.containsKey('cn'),
      ),
      hasLength(1),
    );
  });

  testWidgets('a later page failure keeps rows and Retry fetches the page', (
    tester,
  ) async {
    useTallScreen(tester);
    var pageFetches = 0;
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          final skip = int.parse(request.url.queryParameters['skip']!);
          if (skip == 0) return cacheResponse(cacheRows(0, 5), total: 6);
          if (skip == 5) {
            pageFetches++;
            if (pageFetches == 1) return Response('', 500);
            return cacheResponse([cacheJson('GC0005', 'Cache 5')], total: 6);
          }
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'church');
    await tapLoadMore(tester, cachesMore());
    expect(
      requests.where((request) => request.url.queryParameters['skip'] == '5'),
      hasLength(1),
    );
    expect(find.text('Cache 4'), findsOneWidget);
    expect(find.textContaining('HTTP 500'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(cachesMore(), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Cache 5'), findsOneWidget);
    expect(cachesMore(), findsNothing);
  });

  testWidgets('a new query ignores a late page reply', (tester) async {
    useTallScreen(tester);
    final bristolPage = Completer<Response>();
    await pump(
      tester,
      site: (request) {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Future.value(Response('', 404));
        }
        final params = request.url.queryParameters;
        if (params['cn'] == 'Norwich') {
          return Future.value(
            cacheResponse([cacheJson('GCNOR', 'Norwich Church')], total: 1),
          );
        }
        if (params['skip'] == '5') return bristolPage.future;
        return Future.value(cacheResponse(cacheRows(0, 5), total: 6));
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'Bristol');
    await tapLoadMore(tester, cachesMore());
    expect(
      requests.any(
        (request) =>
            request.url.queryParameters['cn'] == 'Bristol' &&
            request.url.queryParameters['skip'] == '5',
      ),
      isTrue,
    );

    await tester.enterText(find.byType(TextField), 'Norwich');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Norwich Church'), findsOneWidget);

    bristolPage.complete(
      cacheResponse([cacheJson('GC0005', 'Bristol Extra')], total: 6),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Norwich Church'), findsOneWidget);
    expect(find.text('Bristol Extra'), findsNothing);
  });

  testWidgets('a short live edit clears a pending paging spinner', (
    tester,
  ) async {
    useTallScreen(tester);
    final page2 = Completer<Response>();
    await pump(
      tester,
      site: (request) {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Future.value(Response('', 404));
        }
        final skip = request.url.queryParameters['skip'];
        if (skip == '5') return page2.future;
        return Future.value(cacheResponse(cacheRows(0, 5), total: 6));
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'church');
    await tapLoadMore(tester, cachesMore());
    expect(
      requests.any((request) => request.url.queryParameters['skip'] == '5'),
      isTrue,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await type(tester, 'ch');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    page2.complete(cacheResponse([cacheJson('GC0005', 'Cache 50')], total: 6));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Cache 50'), findsNothing);
  });

  testWidgets('paging stops at the one thousand row cap', (tester) async {
    useTallScreen(tester);
    final skips = <int>[];
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          final skip = int.parse(request.url.queryParameters['skip']!);
          skips.add(skip);
          return cacheResponse(cacheRows(0, 50), total: 1001);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'church');
    for (var i = 0; i < 10; i++) {
      await tapLoadMore(tester, cachesMore());
    }
    expect(skips.last, 950);
    expect(skips.contains(1000), isFalse);
    expect(cachesMore(), findsNothing);
  });

  testWidgets('a Basic name search filters nearby caches by name', (
    tester,
  ) async {
    useTallScreen(tester);
    await pump(
      tester,
      premium: false,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([
            cacheJson('GCSANKEY', 'Sankey Valley Stroll - Canal Side'),
            cacheJson('GCOTHER', 'Unrelated Cache'),
          ], total: 2);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley stroll');

    expect(
      requests.where(
        (request) => request.url.queryParameters.containsKey('cn'),
      ),
      isEmpty,
    );
    final nearbyReq = requests.firstWhere(
      (request) => request.url.path == '/api/proxy/web/search/v2',
    );
    final params = nearbyReq.url.queryParameters;
    expect(params['origin'], '51.45,-2.59');
    expect(params['rad'], '16000');
    expect(params['take'], '500');
    expect(params['skip'], '0');
    expect(params['sort'], 'distance');
    expect(params['asc'], 'true');
    expect(params['app'], 'kitko');
    expect(params.containsKey('cn'), isFalse);
    expect(params.containsKey('dorigin'), isFalse);
    final box = params['box']!.split(',').map(double.parse).toList();
    expect(box[0], closeTo(51.6746, 0.0001));
    expect(box[1], closeTo(-2.9504, 0.0001));
    expect(box[2], closeTo(51.2254, 0.0001));
    expect(box[3], closeTo(-2.2296, 0.0001));
    expect(find.text('Sankey Valley Stroll - Canal Side'), findsOneWidget);
    expect(find.text('Unrelated Cache'), findsNothing);
    expect(find.text(localNameNote), findsOneWidget);
  });

  testWidgets('a Basic name search reuses the area until the map moves', (
    tester,
  ) async {
    useTallScreen(tester);
    await pump(
      tester,
      premium: false,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([
            cacheJson('GCSANKEY', 'Sankey Valley Stroll - Canal Side'),
          ], total: 1);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley stroll');
    await searchFor(tester, 'sankey valley');

    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);

    expect(
      requests.where(
        (request) => request.url.path == '/api/proxy/web/search/v2',
      ),
      hasLength(1),
    );
    expect(find.text('Sankey Valley Stroll - Canal Side'), findsOneWidget);

    reference.centre = (lat: 52, lon: -2.59);
    await searchFor(tester, 'sankey valley');

    expect(
      requests.where(
        (request) => request.url.path == '/api/proxy/web/search/v2',
      ),
      hasLength(2),
    );
  });

  testWidgets('a Basic name search matches misspelled names', (tester) async {
    useTallScreen(tester);
    await pump(
      tester,
      premium: false,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([
            cacheJson('GCSANKEY', 'Sankey Valley Stroll - Canal Side'),
            cacheJson('GCOTHER', 'Trucks and rodents'),
          ], total: 2);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sanky valley strol');

    expect(find.text('Sankey Valley Stroll - Canal Side'), findsOneWidget);
    expect(find.text('Trucks and rodents'), findsNothing);
  });

  testWidgets('a Basic name search ranks the closest name first', (
    tester,
  ) async {
    useTallScreen(tester);
    await pump(
      tester,
      premium: false,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([
            cacheJson('GCPART', 'Sankey Valley'),
            cacheJson('GCEXACT', 'Sankey Valley Stroll - Canal Side'),
            cacheJson('GCOTHER', 'Unrelated Cache'),
          ], total: 3);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley stroll');

    final exact = find.text('Sankey Valley Stroll - Canal Side');
    final partial = find.text('Sankey Valley');
    expect(exact, findsOneWidget);
    expect(partial, findsOneWidget);
    expect(find.text('Unrelated Cache'), findsNothing);
    expect(
      tester.getTopLeft(exact).dy,
      lessThan(tester.getTopLeft(partial).dy),
    );
  });

  testWidgets('equal Basic matches keep scan order', (tester) async {
    useTallScreen(tester);
    final names = [
      for (var i = 0; i < 40; i++)
        'Sankey Valley ${i.toString().padLeft(2, '0')}',
    ];
    await pump(
      tester,
      premium: false,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([
            for (var i = 0; i < names.length; i++)
              cacheJson('GC${i.toString().padLeft(4, '0')}', names[i]),
          ], total: names.length);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley');

    final visible = [for (final name in names.take(5)) find.text(name)];
    for (final row in visible) {
      expect(row, findsOneWidget);
    }
    for (var i = 1; i < visible.length; i++) {
      expect(
        tester.getTopLeft(visible[i]).dy,
        greaterThan(tester.getTopLeft(visible[i - 1]).dy),
      );
    }
  });

  testWidgets(
    'a Basic name search scans later pages for five matches and shows five',
    (tester) async {
      useTallScreen(tester);
      final nonMatching = cacheRows(0, 497);
      final firstMatches = [
        cacheJson('GCM001', 'Sankey Valley Stroll 0'),
        cacheJson('GCM002', 'Sankey Valley Stroll 1'),
        cacheJson('GCM003', 'Sankey Valley Stroll 2'),
      ];
      final secondMatches = [
        for (var i = 3; i < 7; i++)
          cacheJson('GCM00${i + 1}', 'Sankey Valley Stroll $i'),
      ];
      await pump(
        tester,
        premium: false,
        site: (request) async {
          if (request.url.path == '/api/proxy/web/search/v2') {
            final skip = int.parse(request.url.queryParameters['skip']!);
            if (skip == 0) {
              return cacheResponse([
                ...firstMatches,
                ...nonMatching,
              ], total: 600);
            }
            if (skip == 500) {
              return cacheResponse([
                ...secondMatches,
                ...cacheRows(0, 96),
              ], total: 600);
            }
          }
          return Response('', 404);
        },
        osm: (_) async => Response('{"features": []}', 200),
      );

      await searchFor(tester, 'sankey valley stroll');

      final searchReqs = requests
          .where((request) => request.url.path == '/api/proxy/web/search/v2')
          .toList();
      expect(
        searchReqs
            .map((request) => request.url.queryParameters['skip'])
            .toList(),
        ['0', '500'],
      );
      expect(
        searchReqs.any(
          (request) => request.url.queryParameters.containsKey('cn'),
        ),
        isFalse,
      );
      for (var i = 0; i < 5; i++) {
        expect(find.text('Sankey Valley Stroll $i'), findsOneWidget);
      }
      expect(find.text('Sankey Valley Stroll 5'), findsNothing);
      expect(find.text(localNameNote), findsOneWidget);

      await tapLoadMore(tester, cachesMore());
      expect(find.text('Sankey Valley Stroll 5'), findsOneWidget);
      expect(find.text('Sankey Valley Stroll 6'), findsOneWidget);
      expect(cachesMore(), findsNothing);
      expect(
        requests
            .where((request) => request.url.path == '/api/proxy/web/search/v2')
            .length,
        2,
      );
    },
  );

  testWidgets('a Basic name scan stops at the five thousand row cap', (
    tester,
  ) async {
    final skips = <int>[];
    await pump(
      tester,
      premium: false,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          final skip = int.parse(request.url.queryParameters['skip']!);
          skips.add(skip);
          return cacheResponse(cacheRows(0, 500), total: 9000);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley stroll');

    expect(skips, [0, 500, 1000, 1500, 2000, 2500, 3000, 3500, 4000, 4500]);
    expect(find.text('No results'), findsOneWidget);
    expect(find.text(localNameNote), findsOneWidget);
  });

  testWidgets('a name search shows the cache section spinner at once', (
    tester,
  ) async {
    useTallScreen(tester);
    final cachePage = Completer<Response>();
    await pump(
      tester,
      premium: false,
      site: (request) {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cachePage.future;
        }
        return Future.value(Response('', 404));
      },
      osm: (_) async => placeResponse('Sankey Valley Park'),
    );

    await searchFor(tester, 'sankey valley');

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.widgetWithText(ListTile, 'Sankey Valley Park'), findsOneWidget);
    expect(find.text('Caches'), findsOneWidget);
    expect(find.text(localNameNote), findsOneWidget);
    expect(find.byKey(const ValueKey('search-caches-loading')), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(localNameNote)).dy,
      greaterThan(tester.getTopLeft(find.text('Caches')).dy),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('search-caches-loading'))).dy,
      greaterThan(tester.getTopLeft(find.text(localNameNote)).dy),
    );

    cachePage.complete(
      cacheResponse([cacheJson('GCSANKEY', 'Sankey Valley Stroll')]),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);
    expect(find.text('Sankey Valley Stroll'), findsOneWidget);
  });

  testWidgets('a Basic scan fetches pages in parallel and waits for all', (
    tester,
  ) async {
    useTallScreen(tester);
    final page500 = Completer<Response>();
    final page1000 = Completer<Response>();
    await pump(
      tester,
      premium: false,
      site: (request) {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Future.value(Response('', 404));
        }
        final skip = request.url.queryParameters['skip'];
        if (skip == '0') {
          return Future.value(
            cacheResponse([
              cacheJson('GCM001', 'Sankey Valley Stroll 1'),
              ...cacheRows(1, 499),
            ], total: 1500),
          );
        }
        if (skip == '500') return page500.future;
        if (skip == '1000') return page1000.future;
        return Future.value(Response('', 404));
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley stroll');

    final skips = requests
        .where((request) => request.url.path == '/api/proxy/web/search/v2')
        .map((request) => request.url.queryParameters['skip'])
        .toList();
    expect(skips, ['0', '500', '1000']);
    expect(find.byKey(const ValueKey('search-caches-loading')), findsOneWidget);
    expect(find.text('Sankey Valley Stroll 1'), findsNothing);

    page500.complete(
      cacheResponse([
        cacheJson('GCM002', 'Sankey Valley Stroll 2'),
        ...cacheRows(1, 499),
      ], total: 1500),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('search-caches-loading')), findsOneWidget);
    expect(find.text('Sankey Valley Stroll 1'), findsNothing);
    expect(find.text('Sankey Valley Stroll 2'), findsNothing);

    page1000.complete(
      cacheResponse([
        cacheJson('GCM003', 'Sankey Valley Stroll 3'),
      ], total: 1500),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);
    expect(find.text('Sankey Valley Stroll 1'), findsOneWidget);
    expect(find.text('Sankey Valley Stroll 2'), findsOneWidget);
    expect(find.text('Sankey Valley Stroll 3'), findsOneWidget);
  });

  testWidgets('a failed parallel Basic page stops the cache spinner', (
    tester,
  ) async {
    useTallScreen(tester);
    final page500 = Completer<Response>();
    final page1000 = Completer<Response>();
    await pump(
      tester,
      premium: false,
      site: (request) {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Future.value(Response('', 404));
        }
        final skip = request.url.queryParameters['skip'];
        if (skip == '0') {
          return Future.value(cacheResponse(cacheRows(0, 500), total: 1500));
        }
        if (skip == '500') return page500.future;
        if (skip == '1000') return page1000.future;
        return Future.value(Response('', 404));
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley');
    expect(find.byKey(const ValueKey('search-caches-loading')), findsOneWidget);

    page500.complete(Response('', 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('HTTP 500'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);
    expect(find.text('Caches'), findsNothing);

    page1000.complete(
      cacheResponse([cacheJson('GCOLD', 'Sankey Valley Late')], total: 1500),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('HTTP 500'), findsOneWidget);
    expect(find.text('Sankey Valley Late'), findsNothing);
    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);
    expect(find.text('Caches'), findsNothing);
  });

  testWidgets('a short Basic first page continues from its row count', (
    tester,
  ) async {
    useTallScreen(tester);
    final skips = <String>[];
    await pump(
      tester,
      premium: false,
      site: (request) async {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Response('', 404);
        }
        final skip = request.url.queryParameters['skip']!;
        skips.add(skip);
        if (skip == '0') {
          return cacheResponse([
            cacheJson('GCM001', 'Sankey Valley Stroll 1'),
            cacheJson('GCM002', 'Sankey Valley Stroll 2'),
          ], total: 600);
        }
        if (skip == '2') {
          return cacheResponse([
            cacheJson('GCM003', 'Sankey Valley Stroll 3'),
            ...cacheRows(0, 499),
          ], total: 600);
        }
        if (skip == '502') {
          return cacheResponse(cacheRows(0, 98), total: 600);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley stroll');

    expect(skips, ['0', '2', '502']);
    expect(find.text('Sankey Valley Stroll 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);
  });

  testWidgets('a new query ignores a pending Basic scan', (tester) async {
    useTallScreen(tester);
    final oldPage500 = Completer<Response>();
    final oldPage1000 = Completer<Response>();
    var firstPages = 0;
    await pump(
      tester,
      premium: false,
      site: (request) {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Future.value(Response('', 404));
        }
        final skip = request.url.queryParameters['skip'];
        if (skip == '0') {
          firstPages++;
          if (firstPages == 1) {
            return Future.value(cacheResponse(cacheRows(0, 500), total: 1500));
          }
          return Future.value(
            cacheResponse([cacheJson('GCNEW', 'Bristol Stroll')], total: 1),
          );
        }
        if (skip == '500') return oldPage500.future;
        if (skip == '1000') return oldPage1000.future;
        return Future.value(Response('', 404));
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley');
    await searchFor(tester, 'bristol');
    expect(find.text('Bristol Stroll'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);

    oldPage500.complete(
      cacheResponse([cacheJson('GCOLD1', 'Sankey Valley Old')], total: 1500),
    );
    oldPage1000.complete(
      cacheResponse([cacheJson('GCOLD2', 'Sankey Valley Old 2')], total: 1500),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Bristol Stroll'), findsOneWidget);
    expect(find.text('Sankey Valley Old'), findsNothing);
    expect(find.text('Sankey Valley Old 2'), findsNothing);
    expect(find.byKey(const ValueKey('search-caches-loading')), findsNothing);
  });

  testWidgets('a Premium name search ranks by similarity not distance', (
    tester,
  ) async {
    useTallScreen(tester);
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return cacheResponse([
            cacheJson('GCPART', 'Sankey Valley'),
            cacheJson('GCEXACT', 'Sankey Valley Stroll - Canal Side'),
          ]);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'sankey valley stroll');

    final exact = find.text('Sankey Valley Stroll - Canal Side');
    final partial = find.text('Sankey Valley');
    expect(exact, findsOneWidget);
    expect(partial, findsOneWidget);
    expect(
      tester.getTopLeft(exact).dy,
      lessThan(tester.getTopLeft(partial).dy),
    );
  });

  testWidgets('loading more Premium results keeps similarity ranking', (
    tester,
  ) async {
    useTallScreen(tester);
    await pump(
      tester,
      site: (request) async {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Response('', 404);
        }
        final skip = request.url.queryParameters['skip'];
        if (skip == '0') {
          return cacheResponse([
            cacheJson('GCWEAK', 'Church Micro'),
            ...cacheRows(0, 4),
          ], total: 6);
        }
        if (skip == '5') {
          return cacheResponse([
            cacheJson('GCSTRONG', 'Church Micro St Mary'),
          ], total: 6);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'church micro st mary');
    expect(find.text('Church Micro St Mary'), findsNothing);

    await tapLoadMore(tester, cachesMore());

    final strong = find.text('Church Micro St Mary');
    final weak = find.text('Church Micro');
    expect(strong, findsOneWidget);
    expect(weak, findsOneWidget);
    expect(tester.getTopLeft(strong).dy, lessThan(tester.getTopLeft(weak).dy));
  });

  testWidgets('equal Premium load more matches keep server order', (
    tester,
  ) async {
    useTallScreen(tester);
    final first = [for (var i = 0; i < 5; i++) 'Church Micro A$i'];
    final rest = [
      for (var i = 0; i < 35; i++)
        'Church Micro B${i.toString().padLeft(2, '0')}',
    ];
    await pump(
      tester,
      site: (request) async {
        if (request.url.path != '/api/proxy/web/search/v2') {
          return Response('', 404);
        }
        final skip = request.url.queryParameters['skip'];
        if (skip == '0') {
          return cacheResponse([
            for (var i = 0; i < first.length; i++) cacheJson('GCA$i', first[i]),
          ], total: 40);
        }
        if (skip == '5') {
          return cacheResponse([
            for (var i = 0; i < rest.length; i++) cacheJson('GCB$i', rest[i]),
          ], total: 40);
        }
        return Response('', 404);
      },
      osm: (_) async => Response('{"features": []}', 200),
    );

    await searchFor(tester, 'church micro');
    await tapLoadMore(tester, cachesMore());

    final visible = [
      for (final name in [...first, ...rest.take(5)]) find.text(name),
    ];
    for (final row in visible) {
      expect(row, findsOneWidget);
    }
    for (var i = 1; i < visible.length; i++) {
      expect(
        tester.getTopLeft(visible[i]).dy,
        greaterThan(tester.getTopLeft(visible[i - 1]).dy),
      );
    }
  });

  testWidgets('typing waits for the 600 ms pause, then searches once', (
    tester,
  ) async {
    final searched = <String>[];
    await pump(
      tester,
      osm: (request) async {
        searched.add(request.url.queryParameters['q']!);
        return Response('{"features": []}', 200);
      },
    );

    await type(tester, 'Bri');
    await tester.pump(const Duration(milliseconds: 300));
    await type(tester, 'Bristol');
    await tester.pump(const Duration(milliseconds: 599));
    expect(searched, isEmpty);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(searched, ['Bristol']);
  });

  testWidgets('a live place search starts at three characters; Enter still '
      'searches less', (tester) async {
    final searched = <String>[];
    await pump(
      tester,
      osm: (request) async {
        searched.add(request.url.queryParameters['q']!);
        return Response('{"features": []}', 200);
      },
    );

    await type(tester, 'Br');
    await tester.pump(const Duration(milliseconds: 600));
    expect(searched, isEmpty);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(searched, ['Br']);
  });

  testWidgets('a code fires live only once it is plausibly complete', (
    tester,
  ) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response.bytes(utf8.encode(codePage), 200);
        }
        return Response('', 404);
      },
    );

    await type(tester, 'GC9XK');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(
      requests.any((request) => request.url.path.startsWith('/geocache/')),
      isFalse,
    );

    await type(tester, 'GC9XKQ');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      requests.any((request) => request.url.path.startsWith('/geocache/')),
      isTrue,
    );
  });

  testWidgets('Enter still resolves a short GC code', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response.bytes(utf8.encode(codePage), 200);
        }
        return Response('', 404);
      },
    );

    await type(tester, 'GC9XK');
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      requests.any((request) => request.url.path.startsWith('/geocache/')),
      isFalse,
    );

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      requests.where((request) => request.url.path.startsWith('/geocache/')),
      hasLength(1),
    );
  });

  testWidgets('Enter still resolves a short TB code', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.contains('/track/details.aspx')) {
          return Response(trackablePage, 200);
        }
        return Response('', 404);
      },
    );

    await type(tester, 'TB7VE');
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      requests.any(
        (request) => request.url.path.contains('/track/details.aspx'),
      ),
      isFalse,
    );

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      requests.where(
        (request) => request.url.path.contains('/track/details.aspx'),
      ),
      hasLength(1),
    );
  });

  testWidgets('old place rows stay until the new reply arrives', (
    tester,
  ) async {
    final norwich = Completer<Response>();
    await pump(
      tester,
      osm: (request) {
        if (request.url.queryParameters['q'] == 'Norwich') {
          return norwich.future;
        }
        return Future.value(
          Response(
            jsonEncode({
              'features': [placeJson('Bristol')],
            }),
            200,
          ),
        );
      },
    );

    await searchFor(tester, 'Bristol');
    expect(find.widgetWithText(ListTile, 'Bristol'), findsOneWidget);

    await type(tester, 'Norwich');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.widgetWithText(ListTile, 'Bristol'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Norwich'), findsNothing);

    norwich.complete(
      Response(
        jsonEncode({
          'features': [placeJson('Norwich')],
        }),
        200,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.widgetWithText(ListTile, 'Norwich'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Bristol'), findsNothing);
  });

  testWidgets('starting a place search drops the old cache section', (
    tester,
  ) async {
    final bristol = Completer<Response>();
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response.bytes(utf8.encode(codePage), 200);
        }
        return Response('', 404);
      },
      osm: (request) {
        if (request.url.queryParameters['q'] == 'Bristol') {
          return bristol.future;
        }
        return Future.value(
          Response(
            jsonEncode({
              'features': [placeJson('Clifton')],
            }),
            200,
          ),
        );
      },
    );

    await searchFor(tester, 'GC9XKQ1');
    expect(find.text('Caches'), findsOneWidget);

    await type(tester, 'Bristol');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Caches'), findsNothing);

    bristol.complete(
      Response(
        jsonEncode({
          'features': [placeJson('Bristol')],
        }),
        200,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.widgetWithText(ListTile, 'Bristol'), findsOneWidget);
  });

  testWidgets('a complete TB code searches live', (tester) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path.contains('/track/details.aspx')) {
          return Response(trackablePage, 200);
        }
        return Response('', 404);
      },
    );

    await type(tester, 'TB7VEQH');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.text('Test Bug'), findsOneWidget);
  });

  testWidgets('a live code failure waits for quiet, and typing cancels it', (
    tester,
  ) async {
    await pump(tester, site: (_) async => Response('', 404));

    await type(tester, 'GC9XKQ1');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.textContaining('No cache with code'), findsNothing);
    expect(find.text('No results'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1499));
    expect(find.textContaining('No cache with code'), findsNothing);
    expect(find.text('No results'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    expect(find.textContaining('No cache with code'), findsOneWidget);

    await type(tester, 'London');
    await tester.pump(const Duration(milliseconds: 3000));
    expect(find.textContaining('No cache with code'), findsNothing);
  });

  testWidgets('typing during the code notice delay suppresses the notice', (
    tester,
  ) async {
    await pump(
      tester,
      site: (request) async {
        if (request.url.path == '/api/proxy/web/search/v2') {
          return Response('{"total": 0, "results": []}', 200);
        }
        return Response('', 404);
      },
    );

    await type(tester, 'GC9XKQ1');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 300));

    await type(tester, 'London');
    await tester.pump(const Duration(milliseconds: 3000));

    expect(find.textContaining('No cache with code'), findsNothing);
    expect(find.text('No results'), findsOneWidget);
  });

  testWidgets('a code reply for old text cannot restore the cache section', (
    tester,
  ) async {
    final code = Completer<Response>();
    final place = Completer<Response>();
    await pump(
      tester,
      site: (request) {
        if (request.url.path.startsWith('/geocache/')) return code.future;
        return Future.value(Response('', 404));
      },
      osm: (_) => place.future,
    );

    await type(tester, 'GC9XKQ1');
    await tester.pump(const Duration(milliseconds: 600));
    await type(tester, 'Bristol');
    await tester.pump(const Duration(milliseconds: 600));

    place.complete(
      Response(
        jsonEncode({
          'features': [placeJson('Bristol')],
        }),
        200,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.widgetWithText(ListTile, 'Bristol'), findsOneWidget);
    expect(find.text('Caches'), findsNothing);

    code.complete(Response.bytes(utf8.encode(codePage), 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Caches'), findsNothing);
  });

  testWidgets('typing while a place search is in flight keeps the body blank', (
    tester,
  ) async {
    final place = Completer<Response>();
    await pump(tester, osm: (_) => place.future);

    await type(tester, 'Bristol');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('No results'), findsNothing);

    await type(tester, 'Bristoll');
    expect(find.text('No results'), findsNothing);
    expect(find.textContaining('Nothing matched'), findsNothing);

    place.complete(
      Response(
        jsonEncode({
          'features': [placeJson('Bristol')],
        }),
        200,
      ),
    );
    await tester.pump();
  });

  testWidgets(
    'clearing the field empties the screen and ignores a late reply',
    (tester) async {
      final place = Completer<Response>();
      final searched = <String>[];
      await pump(
        tester,
        osm: (request) {
          searched.add(request.url.queryParameters['q']!);
          return place.future;
        },
      );

      await type(tester, 'Bristol');
      await tester.pump(const Duration(milliseconds: 600));
      expect(searched, ['Bristol']);

      await type(tester, '');
      expect(find.text('Search geocaching.com'), findsOneWidget);

      place.complete(
        Response(
          jsonEncode({
            'features': [placeJson('Bristol')],
          }),
          200,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Search geocaching.com'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Bristol'), findsNothing);
    },
  );

  testWidgets('Enter saves the trimmed query even with no results', (
    tester,
  ) async {
    final store = _MemoryHistoryStore();
    await pump(tester, historyStore: store);

    await searchFor(tester, '  zzz  ');

    expect(store.terms, ['zzz']);
  });

  testWidgets('live typing does not save a term', (tester) async {
    final store = _MemoryHistoryStore();
    await pump(
      tester,
      historyStore: store,
      osm: (_) async => placeResponse('Bristol'),
    );

    await liveSearch(tester, 'Bristol');

    expect(find.widgetWithText(ListTile, 'Bristol'), findsOneWidget);
    expect(store.terms, isEmpty);
  });

  testWidgets('tapping a place row saves the query that produced it', (
    tester,
  ) async {
    final store = _MemoryHistoryStore();
    await pump(
      tester,
      historyStore: store,
      osm: (_) async => placeResponse('Bristol'),
    );

    await liveSearch(tester, 'Bristol');
    await tester.tap(find.widgetWithText(ListTile, 'Bristol'));
    await tester.pump();

    expect(store.terms, ['Bristol']);
  });

  testWidgets('tapping a cache row saves the query', (tester) async {
    final store = _MemoryHistoryStore();
    await pump(
      tester,
      historyStore: store,
      site: (request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response.bytes(utf8.encode(codePage), 200);
        }
        return Response('{"total": 0, "results": []}', 200);
      },
    );

    await liveSearch(tester, 'GC9XKQ1');
    expect(store.terms, isEmpty);

    await tester.tap(find.byKey(const ValueKey('search-GC9XKQ1')));
    await tester.pump();

    expect(store.terms, ['GC9XKQ1']);
  });

  testWidgets('tapping a trackable row saves the query', (tester) async {
    final store = _MemoryHistoryStore();
    await pump(
      tester,
      historyStore: store,
      site: (request) async {
        if (request.url.path.contains('/track/details.aspx')) {
          return Response(trackablePage, 200);
        }
        return Response('{"total": 0, "results": []}', 200);
      },
    );

    await liveSearch(tester, 'TB7VEQH');
    expect(store.terms, isEmpty);

    await tester.tap(find.byKey(const ValueKey('search-trackable-TB7VEQH')));
    await tester.pump();

    expect(store.terms, ['TB7VEQH']);
  });

  testWidgets('a failed history read leaves search working', (tester) async {
    final store = _MemoryHistoryStore()..readError = Exception('disk');
    await pump(
      tester,
      historyStore: store,
      osm: (_) async => placeResponse('Bristol'),
    );

    await searchFor(tester, 'Bristol');

    expect(find.widgetWithText(ListTile, 'Bristol'), findsOneWidget);
  });

  testWidgets('with history an empty field shows the hint and recents', (
    tester,
  ) async {
    final store = _MemoryHistoryStore(['Bristol', 'GC9XKQ1']);
    await pump(tester, historyStore: store);
    await tester.pump();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, 'Cache name, place, GC or TB code');
    expect(field.decoration?.helperText, isNull);
    expect(find.text('Results open on the map.'), findsNothing);
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    expect(recent('Bristol'), findsOneWidget);
    expect(recent('GC9XKQ1'), findsOneWidget);
    expect(find.text('Search geocaching.com'), findsNothing);
  });

  testWidgets(
    'matching recents stay stacked above results while loading and after',
    (tester) async {
      final store = _MemoryHistoryStore(['Bristol', 'Clifton', 'Norwich']);
      final place = Completer<Response>();
      await pump(tester, historyStore: store, osm: (_) => place.future);
      await tester.pump();

      await type(tester, 'Bri');
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Recent searches'), findsOneWidget);
      expect(find.text('Clear'), findsOneWidget);
      expect(recent('Bristol'), findsOneWidget);
      expect(find.text('Clifton'), findsNothing);
      expect(find.text('Norwich'), findsNothing);

      place.complete(placeResponse('Bristol'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final recentRow = recent('Bristol');
      final result = find.byKey(const ValueKey('search-place-51.45,-2.59'));
      expect(recentRow, findsOneWidget);
      expect(result, findsOneWidget);
      expect(
        tester.getTopLeft(recentRow).dy,
        lessThan(tester.getTopLeft(result).dy),
      );

      await type(tester, 'zzz');
      expect(find.text('Recent searches'), findsNothing);
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  testWidgets('tapping a recent term fills the field and searches at once', (
    tester,
  ) async {
    final store = _MemoryHistoryStore(['Bristol', 'Clifton']);
    final searched = <String>[];
    await pump(
      tester,
      historyStore: store,
      osm: (request) async {
        searched.add(request.url.queryParameters['q']!);
        return Response('{"features": []}', 200);
      },
    );
    await tester.pump();

    await tester.tap(recent('Clifton'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(searched, ['Clifton']);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Clifton',
    );
    expect(store.terms, ['Clifton', 'Bristol']);
  });

  testWidgets('tapping a suggestion fills the field and searches at once', (
    tester,
  ) async {
    final store = _MemoryHistoryStore(['Bristol']);
    final searched = <String>[];
    await pump(
      tester,
      historyStore: store,
      osm: (request) async {
        searched.add(request.url.queryParameters['q']!);
        return Response('{"features": []}', 200);
      },
    );
    await tester.pump();

    await type(tester, 'bri');
    await tester.tap(recent('Bristol'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(searched, ['Bristol']);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Bristol',
    );
    expect(store.terms, ['Bristol']);
  });

  testWidgets('Clear wipes history and returns to the empty state', (
    tester,
  ) async {
    final store = _MemoryHistoryStore(['Bristol', 'Clifton']);
    await pump(tester, historyStore: store);
    await tester.pump();

    await tester.tap(find.text('Clear'));
    await tester.pump();

    expect(store.terms, isEmpty);
    expect(find.text('Recent searches'), findsNothing);
    expect(find.text('Search geocaching.com'), findsOneWidget);
    expect(find.text('Cache name, place, GC or TB code'), findsOneWidget);
    expect(find.text('Results open on the map.'), findsNothing);
  });

  testWidgets('a term saved before the history read returns is kept', (
    tester,
  ) async {
    final store = _MemoryHistoryStore(['Clifton']);
    final gate = Completer<void>();
    store.readGate = gate;
    await pump(tester, historyStore: store);

    await searchFor(tester, 'Bristol');
    gate.complete();
    await tester.pump();
    expect(store.terms, ['Bristol', 'Clifton']);

    await type(tester, '');
    await tester.pump();

    final bristol = recent('Bristol');
    final clifton = recent('Clifton');
    expect(bristol, findsOneWidget);
    expect(clifton, findsOneWidget);
    expect(
      tester.getTopLeft(bristol).dy,
      lessThan(tester.getTopLeft(clifton).dy),
    );
  });

  testWidgets('clearing before the read returns does not restore old terms', (
    tester,
  ) async {
    final store = _MemoryHistoryStore(['Clifton']);
    final gate = Completer<void>();
    store.readGate = gate;
    await pump(tester, historyStore: store);

    await searchFor(tester, 'Bristol');
    await type(tester, '');
    await tester.pump();
    await tester.tap(find.text('Clear'));
    await tester.pump();

    gate.complete();
    await tester.pump();

    expect(store.terms, isEmpty);
    expect(recent('Clifton'), findsNothing);
    expect(find.text('Search geocaching.com'), findsOneWidget);
  });
}

class _MemoryHistoryStore implements SearchHistoryStore {
  _MemoryHistoryStore([List<String> initial = const []]) : terms = [...initial];

  List<String> terms;
  Completer<void>? readGate;
  Object? readError;

  @override
  Future<List<String>> read() async {
    final snapshot = [...terms];
    if (readGate case final gate?) await gate.future;
    if (readError case final error?) throw error;
    return snapshot;
  }

  @override
  Future<void> save(List<String> terms) async {
    this.terms = [...terms];
  }

  @override
  Future<void> clear() async {
    terms = [];
  }
}
