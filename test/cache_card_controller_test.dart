import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/map/cache_card_controller.dart';

import 'support/fake_details_loader.dart';
import 'support/fake_details_logger.dart';

const page = CacheDetails(
  geocode: 'GC9XKQ1',
  owner: 'MapFan',
  galleryGuid: 'gal-9',
);
const photos = [CacheImage(url: 'photo-1')];
final cachedLogs = namedLogs('cached', 25);
final freshLogs = namedLogs('fresh', 60);

List<CacheLog> namedLogs(String prefix, int count) => [
  for (var i = 0; i < count; i++)
    CacheLog(type: 'Found it', author: '$prefix $i', date: 'today', text: ''),
];

CacheLog ownLog(String author) => CacheLog(
  type: 'Found it',
  author: author,
  date: 'today',
  text: '',
  code: 'GL-$author',
);

void main() {
  test('start seeds the cached card before the refresh answers', () async {
    final gate = Completer<void>();
    final fresh = CacheDetails(
      geocode: 'GC9XKQ1',
      owner: 'Fresh',
      galleryGuid: 'gal-9',
    );
    final loader = FakeDetailsLoader(
      page: fresh,
      logs: cachedLogs,
      gallery: photos,
    )..pageGate = gate;
    loader.seedCache(
      page: CacheDetails(geocode: 'GC9XKQ1', owner: 'Cached'),
      logs: cachedLogs,
      gallery: photos,
    );
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    final started = card.start();
    expect(card.page?.owner, 'Cached');
    expect(card.logs, cachedLogs);
    expect(card.gallery, photos);
    expect(loader.pageCalls, 1);
    expect(loader.logCalls, 0);
    expect(loader.galleryCalls, 0);

    gate.complete();
    await started;
    expect(card.page?.owner, 'Fresh');
    expect(loader.logCalls, 1);
    expect(loader.galleryCalls, 1);
  });

  test('start fetches an uncached pin immediately', () async {
    final loader = FakeDetailsLoader(
      page: page,
      logs: cachedLogs,
      gallery: photos,
    );
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    final started = card.start();
    expect(loader.pageCalls, 1);
    expect(card.page, isNull);
    await started;
    expect(card.page, page);
    expect(card.logs, hasLength(25));
    expect(card.gallery, photos);
  });

  test('a background page failure keeps cached content silently', () async {
    final loader = FakeDetailsLoader(
      page: page,
      logs: cachedLogs,
      gallery: photos,
    )..pageError = CacheDetailsException('offline');
    loader.seedCache(page: page, logs: cachedLogs, gallery: photos);
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    await card.start();
    expect(card.page, page);
    expect(card.logs, cachedLogs);
    expect(card.gallery, photos);
    expect(card.pageError, isNull);
    expect(card.loadingPage, isFalse);
  });

  test(
    'a background logs or gallery failure keeps cached sections silently',
    () async {
      final loader =
          FakeDetailsLoader(page: page, logs: cachedLogs, gallery: photos)
            ..logsError = CacheDetailsException('offline logs')
            ..galleryError = CacheDetailsException('offline photos');
      loader.seedCache(page: page, logs: cachedLogs, gallery: photos);
      final card = CacheCardController(
        loader: loader,
        geocode: 'GC9XKQ1',
        onSessionExpired: () {},
      );

      await card.start();
      expect(card.logs, cachedLogs);
      expect(card.gallery, photos);
      expect(card.logsError, isNull);
      expect(card.galleryError, isNull);
    },
  );

  test('cached logs and gallery are refreshed after fresh details', () async {
    const freshPhotos = [CacheImage(url: 'fresh-photo')];
    final loader = FakeDetailsLoader(
      page: page,
      logs: freshLogs,
      gallery: freshPhotos,
    );
    loader.seedCache(page: page, logs: cachedLogs, gallery: photos);
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    await card.start();
    expect(card.logs, hasLength(25));
    expect(card.logs!.first.author, 'fresh 0');
    expect(card.gallery?.single.url, 'fresh-photo');
  });

  test('fresh page without a gallery clears cached photos', () async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(geocode: 'GC9XKQ1'),
    );
    loader.seedCache(
      page: const CacheDetails(geocode: 'GC9XKQ1', galleryGuid: 'gal-9'),
      gallery: photos,
    );
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    await card.start();
    expect(card.gallery, isEmpty);
    expect(loader.galleryCalls, 0);
  });

  test('retrying the gallery clears the error and loads photos', () async {
    final loader = FakeDetailsLoader(page: page, gallery: photos)
      ..galleryError = Exception('Gallery failed');
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    await card.start();
    expect(card.galleryError, isNotNull);

    loader
      ..galleryError = null
      ..gallery = photos;
    await card.retryGallery();
    expect(card.galleryError, isNull);
    expect(card.gallery, photos);
  });

  test('a failed gallery retry keeps the error and shows no photos', () async {
    final loader = FakeDetailsLoader(page: page, gallery: photos)
      ..galleryError = Exception('Gallery failed');
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    await card.start();
    expect(card.galleryError, isNotNull);

    loader.galleryError = Exception('Gallery still failed');
    await card.retryGallery();
    expect(card.galleryError, isNotNull);
    expect(card.gallery, isNull);
  });

  test(
    'background session expiry keeps cached content and does not sign in',
    () async {
      var expired = false;
      final loader = FakeDetailsLoader(page: page)
        ..pageError = SessionExpiredException();
      loader.seedCache(page: page);
      final card = CacheCardController(
        loader: loader,
        geocode: 'GC9XKQ1',
        onSessionExpired: () => expired = true,
      );

      await card.start();
      expect(card.page, page);
      expect(expired, isFalse);
    },
  );

  test('session expiry with no cache asks the app to sign in', () async {
    var expired = false;
    final loader = FakeDetailsLoader(page: page)
      ..pageError = SessionExpiredException();
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () => expired = true,
    );

    await card.start();
    expect(expired, isTrue);
  });

  test('background 404 clears cached content with the page error', () async {
    final loader = FakeDetailsLoader(page: page)
      ..pageError = CacheGoneException('GC9XKQ1');
    loader.seedCache(page: page, logs: cachedLogs, gallery: photos);
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    await card.start();
    expect(card.page, isNull);
    expect(card.logs, isNull);
    expect(card.gallery, isNull);
    expect(card.pageError, 'No cache with code GC9XKQ1');
    expect(card.locked, isFalse);
  });

  test('background PremiumOnly clears cached content with the lock', () async {
    final loader = FakeDetailsLoader(page: page)
      ..pageError = PremiumOnlyException();
    loader.seedCache(page: page, logs: cachedLogs, gallery: photos);
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    await card.start();
    expect(card.page, isNull);
    expect(card.logs, isNull);
    expect(card.gallery, isNull);
    expect(card.locked, isTrue);
  });

  test(
    'fresh logs reset to page one and discard a late Show 25 more reply',
    () async {
      final gate = Completer<void>();
      final moreGate = Completer<void>();
      final loader = FakeDetailsLoader(page: page, logs: freshLogs)
        ..pageGate = gate
        ..logMoreGate = moreGate;
      loader.seedCache(page: page, logs: cachedLogs, gallery: const []);
      final card = CacheCardController(
        loader: loader,
        geocode: 'GC9XKQ1',
        onSessionExpired: () {},
      );

      final started = card.start();
      final more = card.loadMoreLogs();
      gate.complete();
      await started;
      moreGate.complete();
      await more;

      expect(card.logs, hasLength(25));
      expect(card.logs!.first.author, freshLogs.first.author);
      expect(card.logsPage, 1);
    },
  );

  test('Show 25 more waits while fresh logs load', () async {
    final pageGate = Completer<void>();
    final logsGate = Completer<void>();
    final moreGate = Completer<void>();
    final loader = FakeDetailsLoader(page: page, logs: freshLogs)
      ..pageGate = pageGate
      ..logsGate = logsGate
      ..logMoreGate = moreGate;
    loader.seedCache(page: page, logs: cachedLogs, gallery: const []);
    final card = CacheCardController(
      loader: loader,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );

    final started = card.start();
    pageGate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(card.loadingLogs, isTrue);

    final more = card.loadMoreLogs();
    expect(loader.logCalls, 1, reason: 'more did not start during refresh');

    logsGate.complete();
    await started;
    moreGate.complete();
    await more;

    expect(card.logs, hasLength(25));
    expect(card.logs!.first.author, freshLogs.first.author);
    expect(card.logsPage, 1);
  });

  test(
    'foreground refresh reports failure and routes session expiry',
    () async {
      var expired = 0;
      final loader = FakeDetailsLoader(page: page);
      final card = CacheCardController(
        loader: loader,
        geocode: 'GC9XKQ1',
        onSessionExpired: () => expired++,
      );
      await card.start();

      loader.pageError = CacheDetailsException('Could not read cache GC9XKQ1');
      await card.refreshPage();
      expect(card.pageError, 'Could not read cache GC9XKQ1');
      expect(card.page, page);

      loader.pageError = SessionExpiredException();
      await card.refreshPage();
      expect(expired, 1);
    },
  );

  test('overlapping own logs loads keep the latest result', () async {
    final firstGate = Completer<void>();
    final secondGate = Completer<void>();
    final logger = FakeDetailsLogger(page: page);
    final card = CacheCardController(
      loader: logger,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );
    await card.start();
    expect(card.ownLogs, isEmpty);

    logger
      ..myLogs = [ownLog('first')]
      ..myLogsGate = firstGate;
    final first = card.refreshOwnLogs();
    logger
      ..myLogs = [ownLog('second')]
      ..myLogsGate = secondGate;
    final second = card.refreshOwnLogs();

    secondGate.complete();
    await second;
    expect(card.ownLogs.single.author, 'second');

    firstGate.complete();
    await first;
    expect(card.ownLogs.single.author, 'second');
  });

  test('clearing the card discards an in-flight own logs load', () async {
    final gate = Completer<void>();
    final logger = FakeDetailsLogger(page: page);
    final card = CacheCardController(
      loader: logger,
      geocode: 'GC9XKQ1',
      onSessionExpired: () {},
    );
    await card.start();

    logger
      ..myLogs = [ownLog('late')]
      ..myLogsGate = gate;
    final load = card.refreshOwnLogs();

    logger.pageError = PremiumOnlyException();
    await card.refreshPage();
    expect(card.locked, isTrue);

    gate.complete();
    await load;
    expect(card.ownLogs, isEmpty);
  });

  test('foreground own logs expiry asks the app to sign in', () async {
    var expired = 0;
    final logger = FakeDetailsLogger(page: page)
      ..myLogsError = SessionExpiredException();
    final card = CacheCardController(
      loader: logger,
      geocode: 'GC9XKQ1',
      onSessionExpired: () => expired++,
    );
    await card.start();
    expect(expired, 0);

    await card.refreshPage();
    expect(expired, 1);
  });
}
