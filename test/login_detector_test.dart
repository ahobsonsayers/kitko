import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/auth/login_detector.dart';
import 'package:kitko/auth/session_probe.dart';
import 'package:kitko/auth/session_store.dart';

import 'support/in_memory_secure_storage.dart';

void main() {
  late SessionStore session;
  late Map<String, String> jar;
  late String? userAgent;
  late int probeCalls;

  setUp(() {
    session = SessionStore(InMemorySecureStorage());
    jar = {};
    userAgent = 'TestUA/1.0';
    probeCalls = 0;
  });

  LoginDetector detectorWith({
    SessionProbeResult result = SessionProbeResult.live,
    Duration reProbeAfter = const Duration(seconds: 10),
    Duration? unknownRetryAfter,
    bool jarFails = false,
    SessionProbe? probe,
    SessionStore? store,
  }) => LoginDetector(
    sessionStore: store ?? session,
    readCookies: () async {
      if (jarFails) throw Exception('no platform');
      return jar;
    },
    readUserAgent: () async => userAgent,
    probe:
        probe ??
        (cookies, ua) async {
          probeCalls++;
          return result;
        },
    reProbeAfter: reProbeAfter,
    unknownRetryAfter: unknownRetryAfter ?? const Duration(seconds: 3),
  );

  test('a jar without the login marker is never probed', () async {
    jar = {'__RequestVerificationToken': 't'};

    expect(await detectorWith().poll(), false);
    expect(probeCalls, 0);
    expect(await session.cookies(), isEmpty);
  });

  test('a live session is captured with its user agent', () async {
    jar = {'gspkauth': 'tok', 'other': 'x'};

    expect(await detectorWith().poll(), true);
    expect(await session.cookies(), {'gspkauth': 'tok', 'other': 'x'});
    expect(await session.userAgent(), 'TestUA/1.0');
  });

  test('a session the site refuses is not captured', () async {
    jar = {'gspkauth': 'stale'};

    expect(
      await detectorWith(result: SessionProbeResult.notLive).poll(),
      false,
    );
    expect(await session.cookies(), isEmpty);
  });

  test('a probe that fails leaves the session uncaptured', () async {
    jar = {'gspkauth': 'tok'};

    expect(
      await detectorWith(
        probe: (cookies, ua) async => throw Exception('network'),
      ).poll(),
      false,
    );
    expect(await session.cookies(), isEmpty);
  });

  test('an unchanged jar is not probed twice in a row', () async {
    jar = {'gspkauth': 'tok'};
    final detector = detectorWith();

    expect(await detector.poll(), true);
    expect(await detector.poll(), false);
    expect(probeCalls, 1);
  });

  test(
    'an unchanged jar is probed again after the re-probe interval',
    () async {
      jar = {'gspkauth': 'tok'};
      final detector = detectorWith(
        result: SessionProbeResult.notLive,
        reProbeAfter: Duration.zero,
      );

      expect(await detector.poll(), false);
      expect(await detector.poll(), false);
      expect(probeCalls, 2);
    },
  );

  test('an unknown probe result is retried without waiting', () async {
    // The site was unreachable for a moment: the next poll must try again
    // straight away, not after the re-probe interval.
    jar = {'gspkauth': 'tok'};
    var result = SessionProbeResult.unknown;
    final detector = detectorWith(
      probe: (cookies, ua) async {
        probeCalls++;
        return result;
      },
      reProbeAfter: const Duration(hours: 1),
      unknownRetryAfter: Duration.zero,
    );

    expect(await detector.poll(), false);
    expect(probeCalls, 1);

    result = SessionProbeResult.live;
    expect(await detector.poll(), true);
    expect(probeCalls, 2);
    expect(await session.cookies(), {'gspkauth': 'tok'});
  });

  test('an unreachable site is not probed on every poll', () async {
    // The site cannot be reached: the app must not hammer it once a second
    // for as long as the login screen is open.
    jar = {'gspkauth': 'tok'};
    final detector = detectorWith(
      result: SessionProbeResult.unknown,
      reProbeAfter: const Duration(hours: 1),
      unknownRetryAfter: const Duration(hours: 1),
    );

    expect(await detector.poll(), false);
    expect(await detector.poll(), false);
    expect(await detector.poll(), false);
    expect(probeCalls, 1);
  });

  test('a failed capture can be tried again', () async {
    // A keystore that refuses the write must not lock the user out for
    // good: the claim is released so the next poll can try again.
    jar = {'gspkauth': 'tok'};
    final storage = RecordingSecureStorage()..failing = true;
    final store = SessionStore(storage);
    final detector = detectorWith(store: store, reProbeAfter: Duration.zero);

    expect(await detector.poll(), false);
    storage.failing = false;
    expect(await detector.poll(), true);
    expect(await store.cookies(), {'gspkauth': 'tok'});
  });

  test('a jar that cannot be read is ignored', () async {
    expect(await detectorWith(jarFails: true).poll(), false);
    expect(probeCalls, 0);
  });

  test('a session without a user agent is captured without one', () async {
    jar = {'gspkauth': 'tok'};
    userAgent = null;

    expect(await detectorWith().poll(), true);
    expect(await session.cookies(), {'gspkauth': 'tok'});
    expect(await session.userAgent(), isNull);
  });

  test('cancelling during the user agent write stores nothing', () async {
    jar = {'gspkauth': 'tok'};
    final storage = _GatedKeyStorage('gc_user_agent');
    final store = SessionStore(storage);
    final detector = detectorWith(store: store);
    final poll = detector.poll();
    await storage.started.future;
    detector.cancel();
    storage.gate.complete();

    expect(await poll, false);
    expect(await store.cookies(), isEmpty);
    expect(await store.userAgent(), isNull);
  });

  test('cancelling during the session write stores nothing', () async {
    jar = {'gspkauth': 'tok'};
    final storage = _GatedKeyStorage('gc_session_cookies');
    final store = SessionStore(storage);
    final detector = detectorWith(store: store);
    final poll = detector.poll();
    await storage.started.future;
    detector.cancel();
    storage.gate.complete();

    expect(await poll, false);
    expect(await store.cookies(), isEmpty);
    expect(await store.userAgent(), isNull);
  });

  test(
    'cancelling before a failing session write clears the user agent',
    () async {
      jar = {'gspkauth': 'tok'};
      final storage = _GatedKeyStorage('gc_session_cookies')
        ..failAfterGate = true;
      final store = SessionStore(storage);
      final detector = detectorWith(store: store);
      final poll = detector.poll();
      await storage.started.future;
      detector.cancel();
      storage.gate.complete();

      expect(await poll, false);
      expect(await store.cookies(), isEmpty);
      expect(await store.userAgent(), isNull);
    },
  );

  test('a storage that never answers does not hang the poll', () async {
    jar = {'gspkauth': 'tok'};
    final store = SessionStore(
      NeverCompletingWriteStorage(),
      storageTimeout: const Duration(milliseconds: 50),
    );

    expect(await detectorWith(store: store).poll(), false);
  });
}

class _GatedKeyStorage extends InMemorySecureStorage {
  _GatedKeyStorage(this.gatedKey);

  final String gatedKey;
  final gate = Completer<void>();
  final started = Completer<void>();
  bool failAfterGate = false;

  @override
  Future<void> write(String key, String value) async {
    if (key == gatedKey) {
      if (!started.isCompleted) started.complete();
      await gate.future;
      if (failAfterGate) throw Exception('write failed');
    }
    await super.write(key, value);
  }
}
