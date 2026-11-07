import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/auth/login_detector.dart';
import 'package:geocache/auth/session_probe.dart';
import 'package:geocache/auth/session_store.dart';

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

  test('the poll does not capture after the manual capture did', () async {
    // The user taps "I've signed in" while the poll's probe is still
    // running. The poll's late answer must not store a second time - and
    // must not overwrite the newer jar the manual capture stored.
    jar = {'gspkauth': 'old'};
    final probeGate = Completer<SessionProbeResult>();
    final storage = RecordingSecureStorage();
    final store = SessionStore(storage);
    final detector = detectorWith(
      probe: (cookies, ua) => probeGate.future,
      store: store,
    );

    final poll = detector.poll();
    jar = {'gspkauth': 'new'};
    expect(await detector.captureNow(), true);

    probeGate.complete(SessionProbeResult.live);
    expect(await poll, false);
    expect(await store.cookies(), {'gspkauth': 'new'});
    expect(storage.writes, 2); // the user agent and the cookies, once
  });

  test('the manual capture does not capture after the poll did', () async {
    jar = {'gspkauth': 'tok'};
    final detector = detectorWith();

    expect(await detector.poll(), true);
    expect(await detector.captureNow(), false);
    expect(await session.cookies(), {'gspkauth': 'tok'});
    expect(detector.captured, true);
  });

  test('a failed capture can be tried again', () async {
    // A keystore that refuses the write must not lock the user out for
    // good: the claim is released so the next attempt can try again.
    jar = {'gspkauth': 'tok'};
    final storage = RecordingSecureStorage()..failing = true;
    final store = SessionStore(storage);
    final detector = detectorWith(store: store);

    expect(await detector.poll(), false);
    storage.failing = false;
    expect(await detector.captureNow(), true);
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

  test('captureNow captures the jar without asking the site', () async {
    jar = {'gspkauth': 'tok'};
    final detector = detectorWith(result: SessionProbeResult.notLive);

    expect(await detector.captureNow(), true);
    expect(probeCalls, 0);
    expect(await session.cookies(), {'gspkauth': 'tok'});
  });

  test('captureNow with nothing in the jar captures nothing', () async {
    expect(await detectorWith().captureNow(), false);
    expect(await session.cookies(), isEmpty);
  });

  test('captureNow reports a jar that cannot be read', () async {
    // The manual capture has a human watching: it must say why it failed
    // instead of pretending there was nothing to capture.
    final detector = detectorWith(jarFails: true);

    await expectLater(detector.captureNow(), throwsA(isA<Exception>()));
  });

  test('a storage that fails does not throw out of the poll', () async {
    // The poll runs unattended: a keystore that refuses the write must
    // leave the screen usable, not crash it.
    jar = {'gspkauth': 'tok'};
    final store = SessionStore(RecordingSecureStorage()..failing = true);

    expect(await detectorWith(store: store).poll(), false);
  });

  test('a storage that never answers does not hang the poll', () async {
    jar = {'gspkauth': 'tok'};
    final store = SessionStore(
      NeverCompletingWriteStorage(),
      storageTimeout: const Duration(milliseconds: 50),
    );

    expect(await detectorWith(store: store).poll(), false);
  });
}
