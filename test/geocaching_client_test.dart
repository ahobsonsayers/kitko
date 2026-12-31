import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/app_version.dart';
import 'package:kitko/auth/session_probe.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  final fixtureRaw = File('test/fixtures/search_response.json')
      .readAsStringSync();
  const box = SearchBox(maxLat: 51.5, minLon: -2.6, minLat: 51.4, maxLon: -2.5);
  var tokenCalls = 0;
  late List<Request> requests;

  setUp(() {
    tokenCalls = 0;
    requests = [];
  });

  Future<GeocachingClient> clientWith({
    String body = '',
    int searchStatus = 200,
    int tokenStatus = 200,
    String? tokenBody,
  }) async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123', 'other': 'v'});
    await store.saveUserAgent('TestUA/1.0');
    return GeocachingClient(
      store,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) {
          tokenCalls++;
          if (tokenStatus != 200) return Response('', tokenStatus);
          if (tokenBody != null) return Response(tokenBody, 200);
          return tokenResponse();
        }
        return Response(body.isEmpty ? fixtureRaw : body, searchStatus);
      }),
    );
  }

  /// `at-1` is cached and stale (search 401s); the refreshed token works.
  Future<GeocachingClient> clientWithStale() async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    var tokenN = 0;
    return GeocachingClient(
      store,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) {
          tokenN++;
          tokenCalls++;
          return tokenResponse('at-$tokenN');
        }
        return request.headers['Authorization'] == 'Bearer at-1'
            ? Response('', 401)
            : Response(fixtureRaw, 200);
      }),
    );
  }

  Map<String, Object> locatedRow(String code, double lat) => {
    'code': code,
    'name': code,
    'geocacheType': 2,
    'postedCoordinates': {'latitude': lat, 'longitude': -2.59},
  };

  Map<String, Object> premiumRow(String code) => {
    'code': code,
    'name': 'Locked',
    'geocacheType': 8,
    'premiumOnly': true,
  };

  Future<SearchPage> searchRows(List<Map<String, Object>> results) async {
    final client = await clientWith(
      body: jsonEncode({'total': results.length, 'results': results}),
    );
    return client.searchViewport(lat: 51.45, lon: -2.59, box: box);
  }

  test(
    'fetches token then searches with origin params and auth headers',
    () async {
      final client = await clientWith();

      final page = await client.searchViewport(
        lat: 51.45,
        lon: -2.59,
        box: box,
      );

      final tokenReq = requests[0];
      expect(
        tokenReq.url.toString(),
        'https://www.geocaching.com/account/oauth/token',
      );
      expect(tokenReq.headers['Cookie'], 'gspkauth=tok123; other=v');

      final searchReq = requests[1];
      expect(searchReq.url.host, 'www.geocaching.com');
      expect(searchReq.url.path, '/api/proxy/web/search/v2');
      expect(searchReq.url.queryParameters, {
        'origin': '51.45,-2.59',
        'box': '51.5,-2.6,51.4,-2.5',
        'rad': '16000',
        'take': '500',
        'skip': '0',
        'sort': 'distance',
        'asc': 'true',
        'app': 'kitko',
      });
      expect(searchReq.headers['Authorization'], 'Bearer at-1');

      expect(page.caches.length, 3);
      expect(page.caches.first.geocode, 'GC9XKQ1');
    },
  );

  test('searchViewport pages with skip', () async {
    final client = await clientWith(
      body: jsonEncode({'total': 1200, 'results': []}),
    );

    await client.searchViewport(
      lat: 51.45,
      lon: -2.59,
      box: box,
      take: 500,
      skip: 500,
    );

    final searchReq = requests[1];
    expect(searchReq.url.queryParameters['skip'], '500');
  });

  test(
    'resetSession drops the token so the next request signs in again',
    () async {
      final client = await clientWith();

      await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
      expect(tokenCalls, 1);

      client.resetSession();
      await client.searchViewport(lat: 51.45, lon: -2.59, box: box);

      expect(tokenCalls, 2);
    },
  );

  test('a token reply after resetSession is not cached and fails', () async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    final tokenStarted = Completer<void>();
    final tokenReply = Completer<Response>();
    var tokenCalls = 0;
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          tokenCalls++;
          if (tokenCalls == 1) {
            tokenStarted.complete();
            return tokenReply.future;
          }
          return tokenResponse('at-new');
        }
        return Response(fixtureRaw, 200);
      }),
    );

    final first = client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    await tokenStarted.future;
    client.resetSession();
    tokenReply.complete(tokenResponse('at-old'));

    await expectLater(first, throwsA(isA<SessionExpiredException>()));
    expect(tokenCalls, 1);

    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(tokenCalls, 2);
  });

  test('a profile reply after resetSession is not cached', () async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    final profileStarted = Completer<void>();
    final profileReply = Completer<Response>();
    var profileCalls = 0;
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        profileCalls++;
        if (profileCalls == 1) {
          profileStarted.complete();
          return profileReply.future;
        }
        return Response(
          '{"user:info":{"isLoggedIn":true,"username":"NewUser"}}',
          200,
        );
      }),
    );

    final first = client.profile();
    await profileStarted.future;
    client.resetSession();
    profileReply.complete(
      Response('{"user:info":{"isLoggedIn":true,"username":"OldUser"}}', 200),
    );

    await expectLater(first, throwsA(isA<SessionExpiredException>()));
    final profile = await client.profile();
    expect(profile.username, 'NewUser');
    expect(profileCalls, 2);
  });

  test('a Set-Cookie search reply after resetSession is not stored', () async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    final searchStarted = Completer<void>();
    final searchReply = Completer<Response>();
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        searchStarted.complete();
        return searchReply.future;
      }),
    );

    final search = client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    await searchStarted.future;
    client.resetSession();
    searchReply.complete(
      Response(
        fixtureRaw,
        200,
        headers: {'set-cookie': 'gspkauth=stale; Path=/'},
      ),
    );

    await expectLater(search, throwsA(isA<SessionExpiredException>()));
    expect((await store.cookies())['gspkauth'], 'tok123');
  });

  test('two searches read each session storage key once', () async {
    final storage = _CountingStorage();
    final store = SessionStore(storage);
    await store.save({'gspkauth': 'tok123'});
    await store.saveUserAgent('TestUA/1.0');
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response(fixtureRaw, 200);
      }),
    );

    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    await client.searchViewport(lat: 51.46, lon: -2.60, box: box);

    expect(storage.reads['gc_session_cookies'], 1);
    expect(storage.reads['gc_user_agent'], 1);
  });

  test('parallel searches read each session storage key once', () async {
    final storage = _CountingStorage()..gateNextRead = true;
    final store = SessionStore(storage);
    await store.save({'gspkauth': 'tok123'});
    await store.saveUserAgent('TestUA/1.0');
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response(fixtureRaw, 200);
      }),
    );

    final first = client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    await storage.readEntered.future;
    final second = client.searchViewport(lat: 51.46, lon: -2.60, box: box);
    storage.releaseRead.complete();
    await Future.wait([first, second]);

    expect(storage.reads['gc_session_cookies'], 1);
    expect(storage.reads['gc_user_agent'], 1);
  });

  test('a Set-Cookie merge refreshes the cached headers', () async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    await store.saveUserAgent('TestUA/1.0');
    var searches = 0;
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        searches++;
        if (searches == 1) {
          return Response(
            fixtureRaw,
            200,
            headers: {'set-cookie': 'extra=1; Path=/'},
          );
        }
        return Response(fixtureRaw, 200);
      }),
    );

    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);

    expect(requests.last.headers['Cookie'], 'gspkauth=tok123; extra=1');
  });

  test('resetSession rereads changed session cookies', () async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    await store.saveUserAgent('TestUA/1.0');
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response(fixtureRaw, 200);
      }),
    );

    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    client.resetSession();
    await store.save({'gspkauth': 'new-session'});
    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);

    expect(requests.last.headers['Cookie'], 'gspkauth=new-session');
  });

  test(
    'waitForCookieWrites waits for in-flight merge before a clear',
    () async {
      final storage = _GatedWriteStorage();
      final store = SessionStore(storage);
      await store.save({'gspkauth': 'old'});
      storage.gateNextWrite = true;
      final client = GeocachingClient(
        store,
        client: MockClient((request) async {
          if (request.url.path.contains('oauth/token')) return tokenResponse();
          return Response(
            fixtureRaw,
            200,
            headers: {'set-cookie': 'gspkauth=merged; Path=/'},
          );
        }),
      );

      final search = client.searchViewport(lat: 51.45, lon: -2.59, box: box);
      await storage.writeEntered.future;
      var drained = false;
      final drain = client.waitForCookieWrites().then((_) => drained = true);
      await Future<void>.delayed(Duration.zero);
      expect(drained, isFalse);
      expect((await store.cookies())['gspkauth'], 'old');

      storage.releaseWrite.complete();
      await drain;
      expect(drained, isTrue);
      await search;
      expect((await store.cookies())['gspkauth'], 'merged');

      await store.clear();
      expect(await store.cookies(), isEmpty);
    },
  );

  test('token and search requests carry the client identity headers', () async {
    final client = await clientWith();

    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);

    expect(requests, hasLength(2));
    for (final request in requests) {
      expect(request.headers['User-Agent'], 'TestUA/1.0 $clientUserAgent');
      expect(
        request.headers['Accept-Charset'],
        'utf-8,iso-8859-1;q=0.8,utf-16;q=0.8,*;q=0.7',
      );
      expect(request.headers['Accept-Language'], 'en-US,*;q=0.9');
      expect(request.headers['X-Requested-With'], 'XMLHttpRequest');
    }
  });

  test('without a captured User-Agent the client still names itself', () async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse('at-1');
        }
        return Response(fixtureRaw, 200);
      }),
    );

    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);

    expect(requests, hasLength(2));
    for (final request in requests) {
      expect(
        request.headers['User-Agent'],
        'Mozilla/5.0 (Android 16; Mobile; rv:149.0) Gecko/149.0 '
        '$clientUserAgent',
      );
    }
  });

  test('caches the token across searches', () async {
    final client = await clientWith();
    await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    await client.searchViewport(lat: 51.46, lon: -2.60, box: box);
    expect(tokenCalls, 1);
  });

  test('401 on search throws SessionExpiredException', () async {
    final client = await clientWith(searchStatus: 401);
    await expectLater(
      client.searchViewport(lat: 51.45, lon: -2.59, box: box),
      throwsA(isA<SessionExpiredException>()),
    );
  });

  test(
    'a stale cached token is refreshed once and the search retried',
    () async {
      final client = await clientWithStale();

      final page = await client.searchViewport(
        lat: 51.45,
        lon: -2.59,
        box: box,
      );

      expect(page.caches.length, 3);
      expect(tokenCalls, 2);
    },
  );

  test('a token-endpoint 500 is not "session expired"', () async {
    final client = await clientWith(tokenStatus: 500);
    await expectLater(
      client.searchViewport(lat: 51.45, lon: -2.59, box: box),
      throwsA(isA<SearchFailedException>()),
    );
  });

  test(
    'a 200 token response without the token fields fails, not "expired"',
    () async {
      // The token endpoint answers 200 with an error-shaped body; the search
      // only accepts the real bearer, so a bogus "null null" token 401s into
      // the expired-loop. The client must fail fast instead.
      final store = SessionStore(InMemorySecureStorage());
      await store.save({'gspkauth': 'tok123'});
      final client = GeocachingClient(
        store,
        client: MockClient((request) async {
          if (request.url.path.contains('oauth/token')) {
            tokenCalls++;
            return Response(jsonEncode({'error': 'nope'}), 200);
          }
          return request.headers['Authorization'] == 'Bearer at-1'
              ? Response(fixtureRaw, 200)
              : Response('', 401);
        }),
      );
      await expectLater(
        client.searchViewport(lat: 51.45, lon: -2.59, box: box),
        throwsA(isA<SearchFailedException>()),
      );
    },
  );

  test('a 200 sign-in page for the token routes to sign-in', () async {
    final client = await clientWith(
      tokenBody:
          '<html><form action="/account/signin">'
          '<input name="UsernameOrEmail"></form></html>',
    );
    await expectLater(
      client.searchViewport(lat: 51.45, lon: -2.59, box: box),
      throwsA(isA<SessionExpiredException>()),
    );
    expect(tokenCalls, greaterThanOrEqualTo(1));
  });

  test('a missing longitude is skipped, not a pin at lon 0', () async {
    final client = await clientWith(
      body: jsonEncode({
        'total': 2,
        'results': [
          {
            'code': 'GCHALF',
            'postedCoordinates': {'latitude': 51.5},
          },
          {
            'code': 'GCFULL',
            'postedCoordinates': {'latitude': 51.5, 'longitude': -2.6},
          },
        ],
      }),
    );
    final page = await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(page.caches.map((c) => c.geocode), ['GCFULL']);
  });

  test(
    'a premium row between known caches gets a rounded middle distance',
    () async {
      final page = await searchRows([
        locatedRow('GCNEAR', 51.451),
        premiumRow('GCPREM'),
        locatedRow('GCFAR', 51.453),
      ]);
      expect(page.caches.map((c) => c.geocode), ['GCNEAR', 'GCPREM', 'GCFAR']);
      final premium = page.caches[1];
      expect(premium.hasCoordinates, isFalse);
      expect(premium.premiumOnly, isTrue);
      expect(premium.estimatedDistanceMeters, closeTo(200, 0.001));
    },
  );

  test(
    'a leading premium row is estimated before the first known cache',
    () async {
      final page = await searchRows([
        premiumRow('GCPREM'),
        locatedRow('GCNEAR', 51.451),
      ]);
      expect(page.caches.map((c) => c.geocode), ['GCPREM', 'GCNEAR']);
      expect(page.caches.first.estimatedDistanceMeters, closeTo(100, 0.001));
    },
  );

  test('a premium row after the last known cache adds one kilometre', () async {
    final page = await searchRows([
      locatedRow('GCNEAR', 51.451),
      premiumRow('GCPREM'),
    ]);
    final known = Geolocator.distanceBetween(51.45, -2.59, 51.451, -2.59);
    expect(
      page.caches[1].estimatedDistanceMeters,
      closeTo(known + 1000, 0.001),
    );
  });

  test('a premium row with no known cache gets one kilometre', () async {
    final page = await searchRows([premiumRow('GCPREM')]);
    expect(page.caches.single.estimatedDistanceMeters, 1000);
  });

  test('a non-map postedCoordinates is skipped, not a crash', () async {
    final client = await clientWith(
      body: jsonEncode({
        'total': 2,
        'results': [
          {'code': 'GCSTRINGY', 'postedCoordinates': '51.45,-2.59'},
          {
            'code': 'GCOK2',
            'postedCoordinates': {'latitude': 51.5, 'longitude': -2.6},
          },
        ],
      }),
    );
    final page = await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(page.caches.map((c) => c.geocode), ['GCOK2']);
  });

  test('a non-finite coordinate is skipped, not a pin at infinity', () async {
    final client = await clientWith(
      body:
          '{"total": 2, "results": ['
          '{"code": "GCINF", "geocacheType": 2, '
          '"postedCoordinates": {"latitude": 1e999, "longitude": -2.6}},'
          '{"code": "GCOK3", '
          '"postedCoordinates": {"latitude": 51.5, "longitude": -2.6}}]}',
    );
    final page = await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(page.caches.map((c) => c.geocode), ['GCOK3']);
  });

  test(
    'a non-finite geocacheType keeps the cache with the fallback type',
    () async {
      final client = await clientWith(
        body:
            '{"total": 1, "results": ['
            '{"code": "GCINF", "geocacheType": 1e999, '
            '"postedCoordinates": {"latitude": 51.5, "longitude": -2.6}}]}',
      );
      final page = await client.searchViewport(
        lat: 51.45,
        lon: -2.59,
        box: box,
      );
      expect(page.caches.single.geocode, 'GCINF');
      expect(page.caches.single.typeName, 'Cache');
    },
  );

  test('a non-list results field returns an empty list, not a crash', () async {
    final client = await clientWith(
      body: jsonEncode({'total': 1, 'results': 'garbage'}),
    );
    final page = await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(page.caches, isEmpty);
  });

  test('retry that fails again 401s into SessionExpiredException', () async {
    var searchCalls = 0;
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'x'});
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) {
          tokenCalls++;
          return tokenResponse('at-1');
        }
        searchCalls++;
        return Response('', 401);
      }),
    );
    await expectLater(
      client.searchViewport(lat: 51.45, lon: -2.59, box: box),
      throwsA(isA<SessionExpiredException>()),
    );
    expect(searchCalls, 2);
  });

  test('non-map response bodies return an empty list, not a crash', () async {
    final client = await clientWith(body: '["garbage"]');
    final page = await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(page.caches, isEmpty);
  });

  test('non-map result elements are skipped', () async {
    final client = await clientWith(
      body: '{"total": 2, "results": ["garbage", 42]}',
    );
    final page = await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(page.caches, isEmpty);
  });

  test('malformed results are skipped, valid ones kept', () async {
    final client = await clientWith(
      body: jsonEncode({
        'total': 4,
        'results': [
          {
            'code': 'GCBROKEN',
            'postedCoordinates': {'latitude': 'not-a-number'},
          },
          {'no-coords-at-all': true},
          {
            'code': 'GCOK1',
            'name': 'OK Cache',
            'geocacheType': 3,
            'postedCoordinates': {'latitude': 51.5, 'longitude': -2.6},
          },
        ],
      }),
    );
    final page = await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(page.caches.map((c) => c.geocode), ['GCOK1']);
  });

  test(
    'a premium row with no position stays in the answer without a pin',
    () async {
      final client = await clientWith(
        body: jsonEncode({
          'total': 2,
          'results': [
            {
              'code': 'GC9XKQ2',
              'name': 'Members Only',
              'geocacheType': 2,
              'premiumOnly': true,
            },
            {
              'code': 'GCOK1',
              'name': 'OK Cache',
              'geocacheType': 3,
              'postedCoordinates': {'latitude': 51.5, 'longitude': -2.6},
            },
          ],
        }),
      );
      final page = await client.searchViewport(
        lat: 51.45,
        lon: -2.59,
        box: box,
      );
      expect(page.caches.map((c) => c.geocode), ['GC9XKQ2', 'GCOK1']);
      expect(page.caches.first.hasCoordinates, isFalse);
      expect(page.caches.first.estimatedDistanceMeters, isNotNull);
      expect(page.capped, isFalse);
    },
  );

  test('a total beyond the rows sent marks the answer capped', () async {
    final client = await clientWith(
      body: jsonEncode({
        'total': 500,
        'results': [
          {
            'code': 'GCOK1',
            'postedCoordinates': {'latitude': 51.5, 'longitude': -2.6},
          },
        ],
      }),
    );
    final page = await client.searchViewport(lat: 51.45, lon: -2.59, box: box);
    expect(page.capped, isTrue);
  });

  test('searchByName sends cn with distance origin and no box', () async {
    final client = await clientWith(
      body: jsonEncode({
        'total': 120,
        'results': [locatedRow('GCMATCH', 51.45)],
      }),
    );

    final page = await client.searchByName(
      query: 'church',
      lat: 51.45,
      lon: -2.59,
      take: 50,
      skip: 50,
    );

    final searchReq = requests[1];
    expect(searchReq.url.queryParameters, {
      'origin': '51.45,-2.59',
      'dorigin': '51.45,-2.59',
      'cn': 'church',
      'take': '50',
      'skip': '50',
      'sort': 'distance',
      'asc': 'true',
      'app': 'kitko',
    });
    expect(searchReq.url.queryParameters, isNot(contains('box')));
    expect(searchReq.url.queryParameters, isNot(contains('rad')));
    expect(page.total, 120);
    expect(page.caches.single.geocode, 'GCMATCH');
  });

  test('searchByName keeps a Premium row without coordinates', () async {
    final client = await clientWith(
      body: jsonEncode({
        'total': 1,
        'results': [premiumRow('GCPREM')],
      }),
    );

    final page = await client.searchByName(
      query: 'locked',
      lat: 51.45,
      lon: -2.59,
    );

    expect(page.caches.single.geocode, 'GCPREM');
    expect(page.caches.single.hasCoordinates, isFalse);
  });

  /// A client whose probe talks to [handler] instead of the live site.
  GeocachingClient probeClient(
    Future<Response> Function(Request) handler, {
    Duration? probeTimeout,
  }) => GeocachingClient(
    SessionStore(InMemorySecureStorage()),
    client: MockClient(handler),
    probeTimeout: probeTimeout ?? const Duration(seconds: 10),
  );

  test('a token body means the session is live', () async {
    final client = await clientWith();

    expect(
      await client.probeSession({'gspkauth': 'tok123'}, 'TestUA/1.0'),
      SessionProbeResult.live,
    );
  });

  test(
    'the probe sends the candidate cookies and the webview user agent',
    () async {
      final client = await clientWith();

      await client.probeSession({'gspkauth': 'tok123'}, 'TestUA/1.0');

      final req = requests[0];
      expect(req.url.path, '/account/oauth/token');
      expect(req.headers['Cookie'], 'gspkauth=tok123');
      expect(req.headers['User-Agent'], 'TestUA/1.0 $clientUserAgent');
    },
  );

  test('probeSession does not store Set-Cookie from the probe', () async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'stored'});
    final client = GeocachingClient(
      store,
      client: MockClient(
        (request) async => Response(
          tokenResponse().body,
          200,
          headers: {'set-cookie': 'gspkauth=probe; Path=/'},
        ),
      ),
    );

    expect(
      await client.probeSession({'gspkauth': 'candidate'}, 'TestUA/1.0'),
      SessionProbeResult.live,
    );
    expect((await store.cookies())['gspkauth'], 'stored');
  });

  test('a refused session is not live', () async {
    final client = await clientWith(tokenStatus: 403);

    expect(
      await client.probeSession({'gspkauth': 'tok123'}, 'TestUA/1.0'),
      SessionProbeResult.notLive,
    );
  });

  test('a server error is unknown, not a refusal', () async {
    final client = await clientWith(tokenStatus: 500);

    expect(
      await client.probeSession({'gspkauth': 'tok123'}, 'TestUA/1.0'),
      SessionProbeResult.unknown,
    );
  });

  test('a 200 that is not a token body is not live', () async {
    // The token endpoint answers 302 -> the sign-in page for an anonymous
    // call, and http follows redirects. The result is a 200 with HTML.
    final client = probeClient(
      (_) async => Response('<html>sign in</html>', 200),
    );

    expect(
      await client.probeSession({'gspkauth': 'tok123'}, 'TestUA/1.0'),
      SessionProbeResult.notLive,
    );
  });

  test('a probe that never answers is unknown', () async {
    final client = probeClient(
      (_) => Completer<Response>().future,
      probeTimeout: const Duration(milliseconds: 50),
    );

    expect(
      await client.probeSession({'gspkauth': 'tok123'}, 'TestUA/1.0'),
      SessionProbeResult.unknown,
    );
  });

  test('a probe that cannot reach the site is unknown', () async {
    final client = probeClient((_) async => throw ClientException('no route'));

    expect(
      await client.probeSession({'gspkauth': 'tok123'}, 'TestUA/1.0'),
      SessionProbeResult.unknown,
    );
  });

  /// A client whose search answers [search]; the token is always issued.
  Future<GeocachingClient> clientAnsweringSearch(
    Response Function() search,
  ) async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    return GeocachingClient(
      store,
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return search();
      }),
    );
  }

  Matcher isRateLimited(Duration retryAfter) => throwsA(
    isA<RateLimitedException>().having(
      (e) => e.retryAfter,
      'retryAfter',
      retryAfter,
    ),
  );

  test('Retry-After headers map to bounded waits', () async {
    final past = HttpDate.format(
      DateTime.now().subtract(const Duration(minutes: 5)),
    );
    for (final (headers, seconds) in <(Map<String, String>, int)>[
      ({'retry-after': '30'}, 30),
      (const {}, 60),
      ({'retry-after': '7200'}, 120),
      ({'retry-after': '0'}, 5),
      ({'retry-after': 'soon'}, 60),
      ({'retry-after': past}, 5),
    ]) {
      final client = await clientAnsweringSearch(
        () => Response(fixtureRaw, 429, headers: headers),
      );
      await expectLater(
        client.searchViewport(lat: 51.45, lon: -2.59, box: box),
        isRateLimited(Duration(seconds: seconds)),
        reason: '$headers',
      );
    }
  });

  test('a Retry-After date is honoured', () async {
    final when = HttpDate.format(
      DateTime.now().add(const Duration(seconds: 40)),
    );
    final client = await clientAnsweringSearch(
      () => Response(fixtureRaw, 429, headers: {'retry-after': when}),
    );
    await expectLater(
      client.searchViewport(lat: 51.45, lon: -2.59, box: box),
      throwsA(
        isA<RateLimitedException>().having(
          (e) => e.retryAfter.inSeconds,
          'retryAfter',
          inInclusiveRange(35, 45),
        ),
      ),
    );
  });

  test('a 429 on the token call is not retried', () async {
    final store = SessionStore(InMemorySecureStorage());
    await store.save({'gspkauth': 'tok123'});
    final client = GeocachingClient(
      store,
      client: MockClient((request) async {
        requests.add(request);
        return Response('', 429, headers: {'retry-after': '10'});
      }),
    );
    await expectLater(
      client.searchViewport(lat: 51.45, lon: -2.59, box: box),
      throwsA(isA<RateLimitedException>()),
    );
    expect(requests, hasLength(1));
  });

  test('close closes the underlying client', () {
    final tracking = _CloseTrackingClient((_) async => Response('', 200));
    final client = GeocachingClient(
      SessionStore(InMemorySecureStorage()),
      client: tracking,
    );

    client.close();

    expect(tracking.closed, isTrue);
  });
}

class _CloseTrackingClient extends MockClient {
  _CloseTrackingClient(super.handler);

  bool closed = false;

  @override
  void close() {
    closed = true;
    super.close();
  }
}

class _CountingStorage extends InMemorySecureStorage {
  final reads = <String, int>{};
  bool gateNextRead = false;
  final readEntered = Completer<void>();
  final releaseRead = Completer<void>();

  @override
  Future<String?> read(String key) async {
    reads[key] = (reads[key] ?? 0) + 1;
    if (gateNextRead) {
      gateNextRead = false;
      readEntered.complete();
      await releaseRead.future;
    }
    return super.read(key);
  }
}

class _GatedWriteStorage implements SecureStorageGateway {
  final data = <String, String>{};
  bool gateNextWrite = false;
  final writeEntered = Completer<void>();
  final releaseWrite = Completer<void>();

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    if (gateNextWrite) {
      gateNextWrite = false;
      writeEntered.complete();
      await releaseWrite.future;
    }
    data[key] = value;
  }
}
