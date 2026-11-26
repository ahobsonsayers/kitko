import 'dart:async';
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
  final dnfPage1 = File('test/fixtures/my_logs_dnf_page1.html')
      .readAsStringSync();
  final dnfPage2 = File('test/fixtures/my_logs_dnf_page2.html')
      .readAsStringSync();
  final foundLogs = File('test/fixtures/my_logs_found.html').readAsStringSync();
  final attendedLogs = File('test/fixtures/my_logs_attended.html')
      .readAsStringSync();
  final webcamLogs = File('test/fixtures/my_logs_webcam.html')
      .readAsStringSync();
  final emptyLogs = File('test/fixtures/my_logs_empty.html').readAsStringSync();
  final signInPage = File('test/fixtures/my_logs_signin.html')
      .readAsStringSync();
  final labsLogs = File('test/fixtures/labs_logs.html').readAsStringSync();

  late List<Request> requests;
  late SessionStore session;

  setUp(() async {
    requests = [];
    session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'tok123'});
    await session.saveUserAgent('TestUA/1.0');
  });

  GeocachingClient clientWith(
    Future<Response> Function(Request) handler, {
    Duration logDateTimeout = const Duration(seconds: 6),
  }) => GeocachingClient(
    session,
    client: MockClient((request) async {
      requests.add(request);
      if (request.url.path.contains('oauth/token')) return tokenResponse();
      return handler(request);
    }),
    logDateTimeout: logDateTimeout,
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

  String dnfJson(String code, String name, {bool found = false}) => jsonEncode({
    'total': 1,
    'results': [
      {
        'code': code,
        'name': name,
        'geocacheType': 2,
        'postedCoordinates': {'latitude': 51.45, 'longitude': -2.59},
        'userFound': found,
        'userDidNotFind': !found,
      },
    ],
  });

  test('dnfCaches reads My Logs and keeps only unfound caches', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        if (request.method == 'POST') return Response(dnfPage2, 200);
        return Response(dnfPage1, 200);
      }
      if (request.url.path.startsWith('/geocache/')) {
        return Response('not found', 404);
      }
      return switch (request.url.queryParameters['cn']) {
        'GC100' => Response(dnfJson('GC100', 'First DNF'), 200),
        'GC101' => Response(dnfJson('GC101', 'Found Later', found: true), 200),
        'GC102' => Response('', 500),
        _ => Response(searchRaw, 200),
      };
    });

    final page = await client.dnfCaches();

    expect(page.caches.map((cache) => cache.geocode), ['GC100', 'GC102']);
    expect(page.total, 2);
    expect(page.logDates, {'GC100': '11/20/2026', 'GC102': '11/16/2026'});
    expect(page.caches.first.userDidNotFind, isTrue);
    expect(page.caches.last.hasCoordinates, isFalse);
    expect(page.caches.last.name, 'Missing Cache');
    expect(
      requests.where((request) => request.url.path == '/my/logs.aspx'),
      hasLength(2),
    );
    final post = requests.singleWhere((request) => request.method == 'POST');
    expect(post.bodyFields['__EVENTTARGET'], r'ctl00$ContentBody$pgrTop$ctl08');
    expect(post.bodyFields['__EVENTARGUMENT'], '');
    expect(post.bodyFields['__VIEWSTATE'], 'view-1');
    expect(
      post.headers.keys.map((key) => key.toLowerCase()),
      isNot(contains('x-requested-with')),
    );
  });

  test('dnfCaches resolves only enough for the requested page', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        if (request.method == 'POST') return Response(dnfPage2, 200);
        return Response(dnfPage1, 200);
      }
      if (request.url.path.startsWith('/geocache/')) {
        return Response('not found', 404);
      }
      return switch (request.url.queryParameters['cn']) {
        'GC100' => Response(dnfJson('GC100', 'First DNF'), 200),
        'GC101' => Response(dnfJson('GC101', 'Found Later', found: true), 200),
        _ => Response('', 404),
      };
    });

    final page = await client.dnfCaches(take: 1);

    expect(page.caches.map((cache) => cache.geocode), ['GC100']);
    expect(
      requests.where((request) => request.url.path == '/my/logs.aspx'),
      hasLength(1),
    );
    expect(
      requests.where((request) => request.url.queryParameters['cn'] == 'GC101'),
      isEmpty,
    );
  });

  test('dnfCaches reuses the first page for later skips', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        if (request.method == 'POST') return Response(dnfPage2, 200);
        return Response(dnfPage1, 200);
      }
      if (request.url.path.startsWith('/geocache/')) {
        return Response('not found', 404);
      }
      return switch (request.url.queryParameters['cn']) {
        'GC100' => Response(dnfJson('GC100', 'First DNF'), 200),
        'GC101' => Response(dnfJson('GC101', 'Found Later', found: true), 200),
        'GC102' => Response(dnfJson('GC102', 'Missing Later'), 200),
        _ => Response('', 404),
      };
    });

    final first = await client.dnfCaches(take: 1);
    final second = await client.dnfCaches(skip: 1, take: 1);

    expect(first.caches.map((cache) => cache.geocode), ['GC100']);
    expect(second.caches.map((cache) => cache.geocode), ['GC102']);
    expect(
      requests.where(
        (request) =>
            request.url.path == '/my/logs.aspx' && request.method == 'GET',
      ),
      hasLength(1),
    );
    expect(
      requests.where((request) => request.url.queryParameters['cn'] == 'GC100'),
      hasLength(1),
    );
    expect(
      requests.where((request) => request.url.queryParameters['cn'] == 'GC101'),
      hasLength(1),
    );
  });

  test('a My Logs sign-in page means the session expired', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        return Response(signInPage, 200);
      }
      return Response(searchRaw, 200);
    });

    expect(client.dnfCaches(), throwsA(isA<SessionExpiredException>()));
  });

  test('foundCaches keeps the list when the date read fails', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') return Response('', 500);
      return Response(foundRaw, 200);
    });

    final page = await client.foundCaches(
      username: 'TestCacher',
      includeLogDates: true,
    );

    expect(page.caches, hasLength(2));
    expect(page.logDates, isEmpty);
  });

  test('foundCaches returns before a hanging My Logs date page', () async {
    final hung = Completer<Response>();
    final client = clientWith((request) {
      if (request.url.path == '/my/logs.aspx') return hung.future;
      return Future.value(Response(foundRaw, 200));
    }, logDateTimeout: const Duration(milliseconds: 20));

    final page = await client.foundCaches(
      username: 'TestCacher',
      includeLogDates: true,
    );

    expect(page.caches, hasLength(2));
    expect(page.logDates, isEmpty);
    hung.complete(Response('<html><body></body></html>', 200));
    await Future<void>.delayed(const Duration(milliseconds: 400));
  });

  test('an unreadable My Logs page is a search failure', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        return Response('<html><body>changed</body></html>', 200);
      }
      return Response(searchRaw, 200);
    });

    expect(client.dnfCaches(), throwsA(isA<SearchFailedException>()));
  });

  test('foundCaches reads attended dates when lt=2 has no row', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        final lt = request.url.queryParameters['lt'];
        if (lt == '10') return Response(attendedLogs, 200);
        if (lt == '11') return Response(emptyLogs, 200);
        return Response(foundLogs, 200);
      }
      return Response(foundRaw, 200);
    });

    final page = await client.foundCaches(
      username: 'TestCacher',
      includeLogDates: true,
    );

    expect(page.logDates, {'GC7FND1': '11/19/2026', 'GC7FND2': '11/18/2026'});
    final lts = requests
        .where((request) => request.url.path == '/my/logs.aspx')
        .map((request) => request.url.queryParameters['lt']);
    expect(lts, containsAll(['2', '10']));
    expect(lts, isNot(contains('11')));
  });

  test('foundCaches reads webcam dates when lt=10 has no row', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        return switch (request.url.queryParameters['lt']) {
          '10' => Response(emptyLogs, 200),
          '11' => Response(webcamLogs, 200),
          _ => Response(foundLogs, 200),
        };
      }
      return Response(foundRaw, 200);
    });

    final page = await client.foundCaches(
      username: 'TestCacher',
      includeLogDates: true,
    );

    expect(page.logDates, {'GC7FND1': '11/19/2026', 'GC7FND2': '11/16/2026'});
    final lts = requests
        .where((request) => request.url.path == '/my/logs.aspx')
        .map((request) => request.url.queryParameters['lt']);
    expect(lts, containsAll(['2', '10', '11']));
  });

  test('foundCaches dates lab finds from the labs logs page', () async {
    final labFoundRaw = jsonEncode({
      'total': 1,
      'results': [
        {
          'code': 'GC7LAB1',
          'name': 'Lab Adventure',
          'geocacheType': 1306,
          'postedCoordinates': {'latitude': 51.45, 'longitude': -2.59},
          'userFound': true,
          'userDidNotFind': false,
        },
      ],
    });
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        return Response(emptyLogs, 200);
      }
      if (request.url.host == 'labs.geocaching.com') {
        return Response(labsLogs, 200);
      }
      return Response(labFoundRaw, 200);
    });

    final page = await client.foundCaches(
      username: 'TestCacher',
      includeLogDates: true,
    );

    expect(page.logDates, {'GC7LAB1': 'Nov 15, 2026'});
    expect(
      requests.where(
        (request) =>
            request.url.host == 'labs.geocaching.com' &&
            request.url.path == '/logs',
      ),
      hasLength(1),
    );
  });

  test('a lab cache does not spend the My Logs date budget', () async {
    final mixedFoundRaw = jsonEncode({
      'total': 2,
      'results': [
        {
          'code': 'GC7FND1',
          'name': 'Found One',
          'geocacheType': 2,
          'postedCoordinates': {'latitude': 51.45, 'longitude': -2.59},
          'userFound': true,
          'userDidNotFind': false,
        },
        {
          'code': 'GC7LAB1',
          'name': 'Lab Adventure',
          'geocacheType': 1306,
          'postedCoordinates': {'latitude': 51.46, 'longitude': -2.58},
          'userFound': true,
          'userDidNotFind': false,
        },
      ],
    });
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        if (request.url.queryParameters['lt'] == '2') {
          return Response(foundLogs, 200);
        }
        return Response(emptyLogs, 200);
      }
      if (request.url.host == 'labs.geocaching.com') {
        return Response(labsLogs, 200);
      }
      return Response(mixedFoundRaw, 200);
    });

    final page = await client.foundCaches(
      username: 'TestCacher',
      includeLogDates: true,
    );

    expect(page.logDates, {'GC7FND1': '11/19/2026', 'GC7LAB1': 'Nov 15, 2026'});
    expect(
      requests.where((request) => request.url.path == '/my/logs.aspx'),
      hasLength(1),
    );
  });
}
