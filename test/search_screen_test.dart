import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:geocache/map/map_reference.dart';
import 'package:geocache/search/search_screen.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final foundRaw = File('test/fixtures/found_response.json').readAsStringSync();
  final searchRaw = File('test/fixtures/search_response.json')
      .readAsStringSync();
  final cachePage = File('test/fixtures/cache_page.html').readAsStringSync();

  late List<Request> requests;
  late MapReference reference;
  Cache? shown;
  var expired = false;

  setUp(() {
    requests = [];
    reference = MapReference()..centre = (lat: 51.45, lon: -2.59);
    shown = null;
    expired = false;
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
        home: SearchScreen(
          client: client,
          mapReference: reference,
          onShowOnMap: (cache) => shown = cache,
          onSessionExpired: () => expired = true,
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

  Request lastSearch() =>
      requests.lastWhere((request) => request.url.path.contains('/search/'));

  testWidgets('a name search shows results and opens one on tap', (
    tester,
  ) async {
    await pump(tester, (_) async => Response(foundRaw, 200));

    await searchFor(tester, 'Mingo');

    expect(lastSearch().url.queryParameters['cn'], 'Mingo');
    expect(lastSearch().url.queryParameters['origin'], '51.45,-2.59');
    expect(find.text('A Found Cache'), findsOneWidget);
    expect(find.text('Another Found Cache'), findsOneWidget);

    await tester.tap(find.text('A Found Cache'));
    expect(shown?.geocode, 'GC7FND1');
  });

  testWidgets('an empty answer says no caches were found', (tester) async {
    await pump(
      tester,
      (_) async => Response('{"total": 0, "results": []}', 200),
    );

    await searchFor(tester, 'nothing here');

    expect(find.text('No caches found'), findsOneWidget);
  });

  testWidgets('a failed search can be retried', (tester) async {
    var fail = true;
    await pump(
      tester,
      (_) async => fail ? Response('', 500) : Response(foundRaw, 200),
    );

    await searchFor(tester, 'Mingo');
    expect(find.textContaining('HTTP 500'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('A Found Cache'), findsOneWidget);
  });

  testWidgets('a GC code falls back to the cache page', (tester) async {
    await pump(tester, (request) async {
      if (request.url.path.startsWith('/geocache/')) {
        return Response.bytes(
          utf8.encode(cachePage),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }
      return Response(searchRaw, 200);
    });

    await searchFor(tester, 'GC30');

    expect(find.text('Mingo & Friends'), findsOneWidget);
  });

  testWidgets('a missed code offers the same text as a name search', (
    tester,
  ) async {
    await pump(tester, (request) async {
      if (request.url.path.startsWith('/geocache/')) {
        return Response('not found', 404);
      }
      return Response(searchRaw, 200);
    });

    await searchFor(tester, 'GC30');
    expect(find.textContaining('No cache with code GC30'), findsOneWidget);

    await tester.tap(find.text('Search as name instead'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(lastSearch().url.queryParameters['cn'], 'GC30');
    expect(find.text('Riverside Walk'), findsOneWidget);
  });

  testWidgets('an expired session reports back', (tester) async {
    await pump(tester, (_) async => Response('', 401));

    await searchFor(tester, 'Mingo');

    expect(expired, isTrue);
  });
}
