import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/session_store.dart';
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

  Response pageResponse(String page) => Response.bytes(
    utf8.encode(page),
    200,
    headers: {'content-type': 'text/html; charset=utf-8'},
  );

  Request searchRequest() =>
      requests.lastWhere((request) => request.url.path.contains('/search/'));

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
            'app': 'kitko',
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
            'app': 'kitko',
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
    expect(profile.referenceCode, 'PR12345');
    expect(profile.isPremium, isTrue);
    expect(profile.dateFormat, 'MM/dd/yyyy');
  });

  test('profile is read once per session', () async {
    final client = clientWith((_) async => Response(profileRaw, 200));

    await client.profile();
    await client.profile();

    expect(
      requests.where((r) => r.url.path.contains('serverparameters')).length,
      1,
    );
  });

  test('resetSession makes the next profile read fresh', () async {
    final client = clientWith((_) async => Response(profileRaw, 200));

    await client.profile();
    client.resetSession();
    await client.profile();

    expect(
      requests.where((r) => r.url.path.contains('serverparameters')).length,
      2,
    );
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

  test('lookupCode reads the cache page', () async {
    final client = clientWith((_) async => pageResponse(cachePage));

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
    expect(
      requests.where((request) => request.url.path.contains('/search/')),
      isEmpty,
    );
  });

  test(
    'lookupCode leaves the type unknown when the page has no icon',
    () async {
      const page = '''
<html><body>
  <span id="ctl00_ContentBody_CacheName">No Icon</span>
  <span class="CoordInfoCode">GC30</span>
  <span id="uxLatLon">N 39° 51.180 W 081° 36.270</span>
</body></html>
''';
      final client = clientWith((_) async => pageResponse(page));

      final cache = await client.lookupCode('GC30');

      expect(cache.typeId, isNull);
      expect(cache.typeName, 'Cache');
    },
  );

  test('lookupCode reads find log types as found', () async {
    for (final logType in [2, 10, 11]) {
      final page =
          '''
<html><body>
  <span id="ctl00_ContentBody_CacheName">Found Cache</span>
  <span class="CoordInfoCode">GC30</span>
  <span id="uxLatLon">N 39° 51.180 W 081° 36.270</span>
  <img id="ctl00_ContentBody_GeoNav_logTypeImage"
       src="/images/logtypes/48/$logType.png">
</body></html>
''';
      final client = clientWith((_) async => pageResponse(page));

      final cache = await client.lookupCode('GC30');

      expect(cache.userFound, isTrue, reason: 'log type $logType');
      expect(cache.userDidNotFind, isFalse);
    }
  });

  test('lookupCode reads a did-not-find status from the page', () async {
    const page = '''
<html><body>
  <span id="ctl00_ContentBody_CacheName">DNF Cache</span>
  <span class="CoordInfoCode">GC30</span>
  <span id="uxLatLon">N 39° 51.180 W 081° 36.270</span>
  <img id="ctl00_ContentBody_GeoNav_logTypeImage"
       src="/images/logtypes/48/3.png">
</body></html>
''';
    final client = clientWith((_) async => pageResponse(page));

    final cache = await client.lookupCode('GC30');

    expect(cache.userFound, isFalse);
    expect(cache.userDidNotFind, isTrue);
  });

  test('lookupCode reports a missing code', () async {
    final client = clientWith((_) async => Response('not found', 404));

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

  test('lookupCode marks an unlocked Premium cache', () async {
    const page = '''
<html><body>
  <p class="Warning NoBottomSpacing">This cache is for Premium members only.</p>
  <span id="ctl00_ContentBody_CacheName">Members Only</span>
  <span class="CoordInfoCode">GC9XKQ2</span>
  <span id="uxLatLon">N 51° 27.000 W 002° 35.400</span>
  <svg><use xlink:href="/app/ui-icons/sprites/cache-types.svg#icon-2"/></svg>
</body></html>
''';
    final client = clientWith((_) async => pageResponse(page));

    final cache = await client.lookupCode('GC9XKQ2');
    expect(cache.premiumOnly, isTrue);
    expect(cache.hasCoordinates, isTrue);
    expect(cache.name, 'Members Only');
  });

  test('lookupCode returns a premium-only page without coordinates', () async {
    const premium = '''
<html><body>
  <div class="illustration lock-icon"></div>
  <h1 class="heading-3">Members Only</h1>
  <span class="span__gccode">GC9XKQ2</span>
  <svg><use xlink:href="/app/ui-icons/sprites/cache-types.svg#icon-2"/></svg>
</body></html>
''';
    final client = clientWith((_) async => pageResponse(premium));

    final cache = await client.lookupCode('GC9XKQ2');
    expect(cache.premiumOnly, isTrue);
    expect(cache.name, 'Members Only');
    expect(cache.geocode, 'GC9XKQ2');
    expect(cache.typeId, 2);
    expect(cache.hasCoordinates, isFalse);
  });

  Response dnfPage(String code, String name, {int? logType}) => pageResponse('''
<html><body>
  <span id="ctl00_ContentBody_CacheName">$name</span>
  <span class="CoordInfoCode">$code</span>
  <span id="uxLatLon">N 51° 27.000 W 002° 35.400</span>
  ${logType == null ? '' : '<img id="ctl00_ContentBody_GeoNav_logTypeImage" src="/images/logtypes/48/$logType.png">'}
</body></html>
''');

  test('dnfCaches reads My Logs and keeps only unfound caches', () async {
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        if (request.method == 'POST') return Response(dnfPage2, 200);
        return Response(dnfPage1, 200);
      }
      if (request.url.path.startsWith('/geocache/')) {
        return switch (request.url.path) {
          '/geocache/GC100' => dnfPage('GC100', 'First DNF', logType: 3),
          '/geocache/GC101' => dnfPage('GC101', 'Found Later', logType: 2),
          '/geocache/GC102' => Response('', 500),
          _ => Response('', 404),
        };
      }
      return Response(searchRaw, 200);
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
        return switch (request.url.path) {
          '/geocache/GC100' => dnfPage('GC100', 'First DNF', logType: 3),
          '/geocache/GC101' => dnfPage('GC101', 'Found Later', logType: 2),
          _ => Response('', 404),
        };
      }
      return Response(searchRaw, 200);
    });

    final page = await client.dnfCaches(take: 1);

    expect(page.caches.map((cache) => cache.geocode), ['GC100']);
    expect(
      requests.where((request) => request.url.path == '/my/logs.aspx'),
      hasLength(1),
    );
    expect(
      requests.where((request) => request.url.path == '/geocache/GC101'),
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
        return switch (request.url.path) {
          '/geocache/GC100' => dnfPage('GC100', 'First DNF', logType: 3),
          '/geocache/GC101' => dnfPage('GC101', 'Found Later', logType: 2),
          '/geocache/GC102' => dnfPage('GC102', 'Missing Later', logType: 3),
          _ => Response('', 404),
        };
      }
      return Response(searchRaw, 200);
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
      requests.where((request) => request.url.path == '/geocache/GC100'),
      hasLength(1),
    );
    expect(
      requests.where((request) => request.url.path == '/geocache/GC101'),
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

  test(
    'foundCaches retries a failed first My Logs page on the next search',
    () async {
      var foundLogPageGets = 0;
      final client = clientWith((request) async {
        if (request.url.path == '/my/logs.aspx') {
          if (request.url.queryParameters['lt'] != '2') {
            return Response(emptyLogs, 200);
          }
          foundLogPageGets++;
          if (foundLogPageGets == 1) throw ClientException('offline');
          return Response(foundLogs, 200);
        }
        return Response(foundRaw, 200);
      });

      final first = await client.foundCaches(
        username: 'TestCacher',
        includeLogDates: true,
      );
      final second = await client.foundCaches(
        username: 'TestCacher',
        skip: 1,
        includeLogDates: true,
      );

      expect(first.logDates, isEmpty);
      expect(foundLogPageGets, 2);
      expect(second.logDates, {'GC7FND1': '11/19/2026'});
    },
  );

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

  test(
    'a My Logs sign-in page is a session expiry on every HTML call',
    () async {
      final client = clientWith((_) async => pageResponse(signInPage));
      final details = const CacheDetails(
        geocode: 'GC9XKQ1',
        userToken: 'tkn-1',
      );

      await expectLater(
        client.lookupCode('GC9XKQ1'),
        throwsA(isA<SessionExpiredException>()),
      );
      await expectLater(
        client.loadCacheDetails('GC9XKQ1'),
        throwsA(isA<SessionExpiredException>()),
      );
      await expectLater(
        client.fetchMyLogs(details),
        throwsA(isA<SessionExpiredException>()),
      );
      await expectLater(
        client.loadLogs(details),
        throwsA(isA<SessionExpiredException>()),
      );
      await expectLater(
        client.loadGallery(
          const CacheDetails(geocode: 'GC9XKQ1', galleryGuid: 'g1'),
        ),
        throwsA(isA<SessionExpiredException>()),
      );
      await expectLater(
        client.lookupTrackable('TB1ABC'),
        throwsA(isA<SessionExpiredException>()),
      );
    },
  );

  test('a refresh during a DNF lookup ignores stale results', () async {
    final entered = Completer<void>();
    final gate = Completer<void>();
    var lookups = 0;
    final client = clientWith((request) async {
      if (request.url.path == '/my/logs.aspx') {
        if (request.method == 'POST') return Response(dnfPage2, 200);
        return Response(dnfPage1, 200);
      }
      if (request.url.path == '/geocache/GC100') {
        lookups++;
        if (lookups == 1) {
          entered.complete();
          await gate.future;
        }
        return dnfPage('GC100', 'First DNF', logType: 3);
      }
      if (request.url.path.startsWith('/geocache/')) {
        return dnfPage(request.url.pathSegments.last, 'Other', logType: 3);
      }
      return Response(searchRaw, 200);
    });

    final first = client.dnfCaches(take: 1);
    await entered.future;
    final refreshed = await client.dnfCaches(take: 1);
    gate.complete();
    await first;
    final next = await client.dnfCaches(skip: 1, take: 1);

    final codes = [
      ...refreshed.caches,
      ...next.caches,
    ].map((cache) => cache.geocode).toList();
    expect(codes, hasLength(2));
    expect(codes.toSet(), hasLength(2));
  });

  test('found and owned keep Premium-only rows without coordinates', () async {
    final client = clientWith(
      (_) async => Response(
        jsonEncode({
          'total': 1,
          'results': [
            {
              'code': 'GCPREM',
              'name': 'Locked',
              'geocacheType': 2,
              'premiumOnly': true,
            },
          ],
        }),
        200,
      ),
    );

    final found = await client.foundCaches(username: 'TestCacher');
    expect(found.caches.single.geocode, 'GCPREM');
    expect(found.caches.single.hasCoordinates, isFalse);

    final owned = await client.ownedCaches(username: 'TestCacher');
    expect(owned.caches.single.geocode, 'GCPREM');
    expect(owned.caches.single.hasCoordinates, isFalse);
  });
}
