import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/error_message.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'support/in_memory_secure_storage.dart';

String _fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  final page = _fixture('cache_details_page.html');
  final logbook = _fixture('logbook.json');
  final gallery = _fixture('gallery.html');

  Future<GeocachingClient> clientWith(
    Future<Response> Function(Request request) answer, {
    List<Request>? requests,
  }) async {
    final session = SessionStore(InMemorySecureStorage());
    await session.save({'gspkauth': 'x'});
    return GeocachingClient(
      session,
      client: MockClient((request) {
        requests?.add(request);
        return answer(request);
      }),
    );
  }

  Future<Response> healthy(Request request) async {
    switch (request.url.path) {
      case '/geocache/GC9XKQ1':
        return Response(page, 200);
      case '/seek/geocache.logbook':
        return Response(logbook, 200);
      case '/seek/gallery.aspx':
        return Response(gallery, 200);
    }
    return Response('not found', 404);
  }

  test('a code lookup leaves the page ready for the card', () async {
    final requests = <Request>[];
    final lookupPage = _fixture('cache_page.html');
    final client = await clientWith((request) async {
      if (request.url.path == '/geocache/GC30') {
        // Bytes, so the degree signs survive: Response(body) encodes latin-1.
        return Response.bytes(utf8.encode(lookupPage), 200);
      }
      return Response('not found', 404);
    }, requests: requests);

    await client.lookupCode('GC30');
    final details = await client.loadCacheDetails('GC30');

    expect(details.geocode, 'GC30');
    expect(
      requests.where((request) => request.url.path == '/geocache/GC30'),
      hasLength(1),
      reason: 'the lookup already read the page the card shows',
    );
  });

  test('the details a lookup fills stay bounded to the recent pages', () async {
    final counts = <String, int>{};
    final client = await clientWith((request) async {
      final code = request.url.pathSegments.last;
      counts[code] = (counts[code] ?? 0) + 1;
      return Response.bytes(
        utf8.encode('''
<html><body>
  <span id="ctl00_ContentBody_CacheName">Cache $code</span>
  <span class="CoordInfoCode">$code</span>
  <span id="uxLatLon">N 39° 51.180 W 081° 36.270</span>
</body></html>
'''),
        200,
      );
    });

    for (var n = 0; n < 21; n++) {
      await client.lookupCode('GC$n');
    }
    await client.loadCacheDetails('GC0');
    await client.loadCacheDetails('GC20');

    expect(counts['GC0'], 2, reason: 'the oldest page was evicted');
    expect(counts['GC20'], 1, reason: 'the newest page is still there');
  });

  test('resetSession drops the cached card and its logs', () async {
    final requests = <Request>[];
    final client = await clientWith(healthy, requests: requests);

    final details = await client.loadCacheDetails('GC9XKQ1');
    await client.loadLogs(details);
    final cached = requests.length;

    client.resetSession();
    await client.loadCacheDetails('GC9XKQ1');
    await client.loadLogs(details);

    expect(requests.length, cached + 2);
  });

  test('loads the page, then logs and gallery', () async {
    final requests = <Request>[];
    final client = await clientWith(healthy, requests: requests);

    final details = await client.loadCacheDetails('GC9XKQ1');
    final logs = await client.loadLogs(details);
    final photos = await client.loadGallery(details);

    expect(details.difficulty, 2.0);
    expect(details.owner, 'MapFan');
    expect(logs, hasLength(10));
    expect(photos, hasLength(4));

    final pageRequest = requests.singleWhere(
      (r) => r.url.path == '/geocache/GC9XKQ1',
    );
    expect(pageRequest.url.queryParameters['decrypt'], 'y');

    final logRequest = requests.singleWhere(
      (r) => r.url.path == '/seek/geocache.logbook',
    );
    expect(logRequest.url.queryParameters, {
      'tkn': 'tok-1',
      'idx': '1',
      'num': '25',
      'decrypt': 'false',
    });

    final galleryRequest = requests.singleWhere(
      (r) => r.url.path == '/seek/gallery.aspx',
    );
    expect(galleryRequest.url.queryParameters['guid'], 'gal-9');
  });

  test('the next page of logs asks for the next index', () async {
    final requests = <Request>[];
    final client = await clientWith(healthy, requests: requests);

    final details = await client.loadCacheDetails('GC9XKQ1');
    final first = await client.loadLogs(details);
    await client.loadLogs(details, logPage: 2);
    final again = await client.loadLogs(details);

    final indexes = requests
        .where((r) => r.url.path == '/seek/geocache.logbook')
        .map((r) => r.url.queryParameters['idx']);
    expect(indexes, ['1', '2'], reason: 'idx is the page number, not the row');
    expect(again, same(first), reason: 'page one stays the cached card sample');
  });

  test('the page is fetched once per cache', () async {
    final requests = <Request>[];
    final client = await clientWith(healthy, requests: requests);
    int pageRequests() =>
        requests.where((r) => r.url.path.startsWith('/geocache/')).length;

    await client.loadCacheDetails('GC9XKQ1');
    await client.loadCacheDetails('GC9XKQ1');
    expect(pageRequests(), 1);

    await client.loadCacheDetails('GC9XKQ1', refresh: true);
    expect(pageRequests(), 2);
  });

  test(
    'cachedCard returns the page, logs and gallery held for a code',
    () async {
      final client = await clientWith(healthy);
      expect(client.cachedCard('GC9XKQ1'), isNull);

      final details = await client.loadCacheDetails('GC9XKQ1');
      final logs = await client.loadLogs(details);
      final photos = await client.loadGallery(details);

      final card = client.cachedCard('gc9xkq1');
      expect(card?.details, same(details));
      expect(card?.logs, same(logs));
      expect(card?.gallery, same(photos));
    },
  );

  test('a 404 refresh throws CacheGoneException', () async {
    final client = await clientWith((_) async => Response('nope', 404));

    await expectLater(
      client.loadCacheDetails('GC9XKQ1', refresh: true),
      throwsA(
        isA<CacheGoneException>().having(
          (error) => error.message,
          'message',
          'No cache with code GC9XKQ1',
        ),
      ),
    );
  });

  test('a 404 refresh drops the cached card', () async {
    var gone = false;
    final client = await clientWith((request) async {
      if (gone) return Response('nope', 404);
      return healthy(request);
    });
    final details = await client.loadCacheDetails('GC9XKQ1');
    await client.loadLogs(details);

    gone = true;
    await expectLater(
      client.loadCacheDetails('GC9XKQ1', refresh: true),
      throwsA(isA<CacheGoneException>()),
    );
    expect(client.cachedCard('GC9XKQ1'), isNull);
  });

  test('a Premium-only refresh drops the cached card', () async {
    var locked = false;
    final client = await clientWith((request) async {
      if (locked) {
        return Response(_fixture('cache_details_page_locked.html'), 200);
      }
      return healthy(request);
    });
    final details = await client.loadCacheDetails('GC9XKQ1');
    await client.loadLogs(details);
    await client.loadGallery(details);

    locked = true;
    await expectLater(
      client.loadCacheDetails('GC9XKQ1', refresh: true),
      throwsA(isA<PremiumOnlyException>()),
    );
    expect(client.cachedCard('GC9XKQ1'), isNull);
  });

  test('fresh details without a gallery drop the cached gallery', () async {
    var noGallery = false;
    final withoutGallery = page.replaceAll(
      '<a href="/seek/gallery.aspx?guid=gal-9">Photos (12)</a>',
      '',
    );
    final client = await clientWith((request) async {
      if (request.url.path == '/geocache/GC9XKQ1' && noGallery) {
        return Response(withoutGallery, 200);
      }
      return healthy(request);
    });
    final details = await client.loadCacheDetails('GC9XKQ1');
    await client.loadLogs(details);
    await client.loadGallery(details);

    noGallery = true;
    final fresh = await client.loadCacheDetails('GC9XKQ1', refresh: true);
    expect(fresh.galleryGuid, isNull);
    expect(client.cachedCard('GC9XKQ1')?.gallery, isNull);
  });

  test('a logbook failure leaves the cached page usable', () async {
    final client = await clientWith((request) async {
      if (request.url.path == '/seek/geocache.logbook') {
        return Response('{"status":"fail","data":[]}', 200);
      }
      return healthy(request);
    });

    final details = await client.loadCacheDetails('GC9XKQ1');
    await expectLater(
      client.loadLogs(details),
      throwsA(isA<CacheDetailsException>()),
    );
    expect(await client.loadCacheDetails('GC9XKQ1'), same(details));
  });

  test('a cache without a gallery link skips the gallery request', () async {
    final requests = <Request>[];
    final client = await clientWith(healthy, requests: requests);

    final photos = await client.loadGallery(
      const CacheDetails(geocode: 'GC9XKQ1'),
    );

    expect(photos, isEmpty);
    expect(requests.where((r) => r.url.path == '/seek/gallery.aspx'), isEmpty);
  });

  test('404 and a locked page throw CacheDetailsException', () async {
    final missing = await clientWith((_) async => Response('nope', 404));
    await expectLater(
      missing.loadCacheDetails('GC9XKQ1'),
      throwsA(
        isA<CacheDetailsException>().having(
          (e) => e.message,
          'message',
          contains('No cache'),
        ),
      ),
    );

    final locked = await clientWith(
      (_) async => Response(_fixture('cache_details_page_locked.html'), 200),
    );
    await expectLater(
      locked.loadCacheDetails('GC9XKQ1'),
      throwsA(
        isA<CacheDetailsException>().having(
          (e) => e.message,
          'message',
          contains('Premium'),
        ),
      ),
    );
  });

  test('a 401 during the page fetch is a session expiry', () async {
    final client = await clientWith((_) async => Response('nope', 401));

    await expectLater(
      client.loadCacheDetails('GC9XKQ1'),
      throwsA(isA<SessionExpiredException>()),
    );
  });

  test('the details message reaches the user', () {
    expect(
      requestErrorMessage(
        CacheDetailsException('Details are for Premium members only'),
      ),
      'Details are for Premium members only',
    );
  });

  test('reopening a card reuses its page, first logs and gallery', () async {
    final requests = <Request>[];
    final client = await clientWith(healthy, requests: requests);
    final details = await client.loadCacheDetails('GC9XKQ1');
    final logs = await client.loadLogs(details);
    final photos = await client.loadGallery(details);
    final before = requests.length;

    expect(await client.loadCacheDetails('GC9XKQ1'), same(details));
    expect(await client.loadLogs(details), same(logs));
    expect(await client.loadGallery(details), same(photos));
    expect(requests.length, before);
  });

  test('the 21st opened card drops the oldest whole card and a re-open moves it to newest', () async {
    final requests = <Request>[];
    final client = await clientWith((request) async {
      if (request.url.path.startsWith('/geocache/')) {
        return Response(page, 200);
      }
      if (request.url.path == '/seek/geocache.logbook') {
        return Response(logbook, 200);
      }
      if (request.url.path == '/seek/gallery.aspx') {
        return Response(gallery, 200);
      }
      return Response('not found', 404);
    }, requests: requests);
    Future<void> open(String code) async {
      final details = await client.loadCacheDetails(code);
      await client.loadLogs(details);
      await client.loadGallery(details);
    }

    for (var i = 0; i < 20; i++) {
      await open('GC$i');
    }
    var before = requests.length;
    await open('GC0');
    expect(requests.length, before, reason: 'a hit moves the card to newest');

    await open('GC20');
    before = requests.length;
    await open('GC0');
    expect(requests.length, before, reason: 'the re-opened card survived');
    await open('GC1');
    expect(
      requests.length,
      before + 3,
      reason: 'the oldest card refetches page, first logs and gallery',
    );
  });

  test('the card caches keep the newest twenty entries', () async {
    final logbooks = <String>[];
    final galleries = <String>[];
    final client = await clientWith((request) async {
      if (request.url.path.startsWith('/geocache/')) {
        return Response(page, 200);
      }
      if (request.url.path == '/seek/geocache.logbook') {
        logbooks.add(request.url.queryParameters['tkn'] ?? 'none');
        return Response(logbook, 200);
      }
      if (request.url.path == '/seek/gallery.aspx') {
        galleries.add(request.url.queryParameters['guid'] ?? 'none');
        return Response(gallery, 200);
      }
      return Response('not found', 404);
    });

    for (var i = 0; i < 21; i++) {
      final details = await client.loadCacheDetails('GC$i');
      await client.loadLogs(details);
      await client.loadGallery(details);
    }
    // The 21st card pushed the oldest card out, so its fetches run again.
    final first = await client.loadCacheDetails('GC0');
    await client.loadLogs(first);
    await client.loadGallery(first);

    expect(logbooks, hasLength(22), reason: 'the oldest logbook is evicted');
    expect(galleries, hasLength(22), reason: 'the oldest gallery is evicted');
  });
}
