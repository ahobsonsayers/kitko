import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final foundRaw = File('test/fixtures/found_response.json').readAsStringSync();
  final profileRaw = File('test/fixtures/server_parameters.txt')
      .readAsStringSync();
  final cachePage = File('test/fixtures/cache_page.html').readAsStringSync();
  final searchRaw = File('test/fixtures/search_response.json')
      .readAsStringSync();

  late List<Request> requests;
  late SessionStore session;

  setUp(() async {
    requests = [];
    session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok123'});
    await session.saveUserAgent('TestUA/1.0');
  });

  GeocachingClient clientWith(Future<Response> Function(Request) handler) =>
      GeocachingClient(
        session,
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.contains('oauth/token')) return tokenResponse();
          return handler(request);
        }),
      );

  Request searchRequest() =>
      requests.lastWhere((request) => request.url.path.contains('/search/'));

  test('searchByName asks for a keyword around the map centre', () async {
    final client = clientWith((_) async => Response(foundRaw, 200));

    final page = await client.searchByName(
      query: 'Mingo',
      lat: 51.45,
      lon: -2.59,
    );

    expect(page.total, 120);
    expect(page.caches, hasLength(2));
    expect(searchRequest().url.queryParameters, {
      'origin': '51.45,-2.59',
      'cn': 'Mingo',
      'take': '50',
      'skip': '0',
      'sort': 'distance',
      'asc': 'true',
      'app': 'geocache',
    });
  });

  final userListCases =
      <
        (
          String,
          Future<SearchPage> Function(GeocachingClient),
          Map<String, String>,
        )
      >[
        (
          'foundCaches asks for my finds, archived included',
          (client) => client.foundCaches(username: 'TestCacher'),
          {
            'fb': 'TestCacher',
            'hf': '0',
            'sa': '1',
            'take': '50',
            'skip': '0',
            'sort': 'foundDate',
            'asc': 'false',
            'app': 'geocache',
          },
        ),
        (
          'ownedCaches asks for my hides, newest first',
          (client) => client.ownedCaches(username: 'TestCacher'),
          {
            'hb': 'TestCacher',
            'sa': '1',
            'take': '50',
            'skip': '0',
            'sort': 'placeDate',
            'asc': 'false',
            'app': 'geocache',
          },
        ),
        (
          'dnfCaches asks for caches I logged did-not-find',
          (client) => client.dnfCaches(username: 'TestCacher'),
          {
            'nfb': 'TestCacher',
            'sa': '1',
            'take': '50',
            'skip': '0',
            'sort': 'foundDate',
            'asc': 'false',
            'app': 'geocache',
          },
        ),
      ];

  for (final (name, call, params) in userListCases) {
    test(name, () async {
      final client = clientWith((_) async => Response(foundRaw, 200));

      await call(client);

      expect(searchRequest().url.queryParameters, params);
    });
  }

  test('the second page skips the first page', () async {
    final client = clientWith((_) async => Response(foundRaw, 200));

    await client.foundCaches(username: 'TestCacher', skip: 50);

    expect(searchRequest().url.queryParameters['skip'], '50');
  });

  test('profile reads the username and the large avatar', () async {
    final client = clientWith((_) async => Response(profileRaw, 200));

    final profile = await client.profile();

    expect(profile.username, 'TestCacher');
    expect(profile.avatarUrl, 'https://img.geocaching.com/user/large/abc.jpg');
  });

  test('an anonymous profile response means the session expired', () async {
    const anonymous = '''
var serverParameters = {
  "user:info": {"username": null, "isLoggedIn": false, "avatarUrl": null}
};
''';
    final client = clientWith((_) async => Response(anonymous, 200));

    expect(client.profile(), throwsA(isA<SessionExpiredException>()));
  });

  test('lookupCode returns the exact match from the JSON search', () async {
    final client = clientWith((_) async => Response(foundRaw, 200));

    final cache = await client.lookupCode('GC7FND1');

    expect(cache.geocode, 'GC7FND1');
    expect(searchRequest().url.queryParameters['cn'], 'GC7FND1');
    expect(
      requests.where((request) => request.url.path.startsWith('/geocache/')),
      isEmpty,
    );
  });

  test(
    'lookupCode falls back to the cache page when the search misses',
    () async {
      final client = clientWith((request) async {
        if (request.url.path.startsWith('/geocache/')) {
          return Response.bytes(
            utf8.encode(cachePage),
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }
        return Response(searchRaw, 200);
      });

      final cache = await client.lookupCode('GC30');

      expect(cache.geocode, 'GC30');
      expect(cache.name, 'Mingo & Friends');
      expect(cache.typeId, 2);
      expect(cache.lat, closeTo(39.853, 1e-6));
      expect(cache.lon, closeTo(-81.6045, 1e-6));
      final pageRequest = requests.lastWhere(
        (request) => request.url.path.startsWith('/geocache/'),
      );
      expect(pageRequest.url.path, '/geocache/GC30');
      expect(pageRequest.url.queryParameters['decrypt'], 'y');
    },
  );

  test('lookupCode reports a missing code', () async {
    final client = clientWith((request) async {
      if (request.url.path.startsWith('/geocache/')) {
        return Response('not found', 404);
      }
      return Response(searchRaw, 200);
    });

    expect(
      client.lookupCode('GCXXXX'),
      throwsA(
        isA<CacheLookupException>().having(
          (error) => error.message,
          'message',
          contains('GCXXXX'),
        ),
      ),
    );
  });

  test('lookupCode reports a premium-only page', () async {
    const premium = '''
<html><body>
  <div class="illustration lock-icon"></div>
  <h1 class="heading-3">Premium Cache</h1>
</body></html>
''';
    final client = clientWith((request) async {
      if (request.url.path.startsWith('/geocache/')) {
        return Response(premium, 200);
      }
      return Response(searchRaw, 200);
    });

    expect(
      client.lookupCode('GCXXXX'),
      throwsA(
        isA<CacheLookupException>().having(
          (error) => error.message,
          'message',
          contains('Premium'),
        ),
      ),
    );
  });
}
