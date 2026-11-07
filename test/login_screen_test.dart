import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/auth/login_screen.dart';
import 'package:geocache/auth/session_probe.dart';
import 'package:geocache/auth/session_store.dart';

import 'support/in_memory_secure_storage.dart';

/// A login page that hands out a fixed session, standing in for the WebView.
class FakeLoginPage implements LoginPage {
  FakeLoginPage({
    this.sessionCookies = const {},
    this.sessionUserAgent,
    this.fails = false,
  });

  Map<String, String> sessionCookies;
  final String? sessionUserAgent;
  final bool fails;

  /// Holds the cookie read open after the first one, so a capture can be
  /// kept mid-flight.
  Completer<void>? gate;
  int reads = 0;

  @override
  Widget widget() => const SizedBox.shrink();

  @override
  Future<Map<String, String>> cookies() async {
    reads++;
    if (gate != null && reads > 1) await gate!.future;
    if (fails) throw Exception('no platform');
    return sessionCookies;
  }

  @override
  Future<String?> userAgent() async => sessionUserAgent;

  @override
  void reload() {}
}

void main() {
  late SessionStore session;

  setUp(() {
    session = SessionStore(InMemorySecureStorage());
  });

  Future<void> pumpLogin(
    WidgetTester tester, {
    required LoginPage page,
    required VoidCallback onLoggedIn,
    SessionProbeResult probeResult = SessionProbeResult.live,
    SessionProbe? probe,
    SessionStore? sessionStore,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(
          sessionStore: sessionStore ?? session,
          onLoggedIn: onLoggedIn,
          probe: probe ?? (cookies, userAgent) async => probeResult,
          loginPage: page,
        ),
      ),
    );
    await tester.pump();
  }

  /// A screen whose probe stays silent until the returned gate completes.
  Future<Completer<SessionProbeResult>> pumpGatedProbe(
    WidgetTester tester, {
    required LoginPage page,
    required VoidCallback onLoggedIn,
    SessionStore? sessionStore,
  }) async {
    final gate = Completer<SessionProbeResult>();
    await pumpLogin(
      tester,
      page: page,
      onLoggedIn: onLoggedIn,
      sessionStore: sessionStore,
      probe: (cookies, userAgent) => gate.future,
    );
    return gate;
  }

  testWidgets('the login marker saves the cookies and the user agent', (
    tester,
  ) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(
        sessionCookies: {'gspkauth': 'token', 'other': 'x'},
        sessionUserAgent: 'TestUA/1.0',
      ),
      onLoggedIn: () => loggedIn = true,
    );

    await tester.tap(find.text("I've signed in"));
    await tester.pump();
    await tester.pump();

    expect(loggedIn, true);
    expect(await session.cookies(), {'gspkauth': 'token', 'other': 'x'});
    expect(await session.userAgent(), 'TestUA/1.0');
  });

  testWidgets('without the login marker nothing is written and the user is '
      'told why', (tester) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(
        sessionCookies: {'__RequestVerificationToken': 't'},
        sessionUserAgent: 'TestUA/1.0',
      ),
      onLoggedIn: () => loggedIn = true,
    );

    await tester.tap(find.text("I've signed in"));
    await tester.pump();
    await tester.pump();

    expect(loggedIn, false);
    expect(await session.cookies(), isEmpty);
    expect(await session.userAgent(), isNull);
    expect(find.textContaining('No session found'), findsOneWidget);
  });

  testWidgets('a failed capture is reported, not crashed', (tester) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(fails: true),
      onLoggedIn: () => loggedIn = true,
    );

    await tester.tap(find.text("I've signed in"));
    await tester.pump();
    await tester.pump();

    expect(loggedIn, false);
    expect(await session.cookies(), isEmpty);
    expect(find.textContaining('Cookie capture failed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a keystore that refuses the write says so', (tester) async {
    // The user signed in; the capture failed. Telling them "no session
    // found - sign in first" would send them back to the sign-in page for
    // no reason.
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(sessionCookies: {'gspkauth': 'token'}),
      onLoggedIn: () => loggedIn = true,
      sessionStore: SessionStore(RecordingSecureStorage()..failing = true),
    );

    await tester.tap(find.text("I've signed in"));
    await tester.pump();
    await tester.pump();

    expect(loggedIn, false);
    expect(find.textContaining('Cookie capture failed'), findsOneWidget);
    expect(find.textContaining('No session found'), findsNothing);
  });

  testWidgets('a session that appears in the jar is captured without a tap', (
    tester,
  ) async {
    var loggedIn = false;
    final page = FakeLoginPage();

    await pumpLogin(tester, page: page, onLoggedIn: () => loggedIn = true);

    // The jar is still empty: nothing happens.
    await tester.pump(const Duration(seconds: 1));
    expect(loggedIn, false);

    // The user signs in on the website; the cookie lands in the jar.
    page.sessionCookies = {'gspkauth': 'token', 'other': 'x'};
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(loggedIn, true);
    expect(await session.cookies(), {'gspkauth': 'token', 'other': 'x'});
  });

  testWidgets('a session the site refuses is not captured without a tap', (
    tester,
  ) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(sessionCookies: {'gspkauth': 'stale'}),
      onLoggedIn: () => loggedIn = true,
      probeResult: SessionProbeResult.notLive,
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(loggedIn, false);
    expect(await session.cookies(), isEmpty);
  });

  testWidgets('the manual link works while a probe is still running', (
    tester,
  ) async {
    // The probe can take its full timeout when the site cannot be reached.
    // The escape hatch must not be dead while that happens.
    var loggedIn = false;
    final probeGate = Completer<SessionProbeResult>();
    final page = FakeLoginPage(sessionCookies: {'gspkauth': 'token'});
    Widget screen() => MaterialApp(
      home: LoginScreen(
        sessionStore: session,
        onLoggedIn: () => loggedIn = true,
        probe: (cookies, userAgent) => probeGate.future,
        loginPage: page,
      ),
    );

    await tester.pumpWidget(screen());
    await tester.pump();

    // A tick starts a probe that never answers.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    // A rebuild must not disable the escape hatch while the probe runs.
    await tester.pumpWidget(screen());
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, "I've signed in"))
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.text("I've signed in"));
    await tester.pump();
    await tester.pump();

    expect(loggedIn, true);
    expect(await session.cookies(), {'gspkauth': 'token'});
  });

  testWidgets('the poll and the manual link do not both capture', (
    tester,
  ) async {
    // The poll's probe is still running when the user taps the link. Both
    // paths reach a live session, and exactly one capture and one "logged
    // in" must happen - a second pop would take the app's home route with
    // it.
    var loggedIn = 0;
    final probeGate = await pumpGatedProbe(
      tester,
      page: FakeLoginPage(sessionCookies: {'gspkauth': 'token'}),
      onLoggedIn: () => loggedIn++,
    );

    // A tick starts a probe that will not answer yet.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    // The user taps the link while that probe is still in flight.
    await tester.tap(find.text("I've signed in"));
    await tester.pump();
    await tester.pump();

    // Now the probe answers: the session is live after all.
    probeGate.complete(SessionProbeResult.live);
    await tester.pump();
    await tester.pump();

    expect(loggedIn, 1);
    expect(await session.cookies(), {'gspkauth': 'token'});
  });

  testWidgets('the manual link does not report back twice', (tester) async {
    // The poll captures the session first, and only then does the manual
    // capture finish. The manual path must not report a second time - a
    // second pop takes the app's home route with it.
    var loggedIn = 0;
    final page = FakeLoginPage(sessionCookies: {'gspkauth': 'token'});
    final probeGate = await pumpGatedProbe(
      tester,
      page: page,
      onLoggedIn: () => loggedIn++,
    );

    // A tick starts a probe that will not answer yet.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    // The user taps the link; its cookie read is held open.
    final readGate = Completer<void>();
    page.gate = readGate;
    await tester.tap(find.text("I've signed in"));
    await tester.pump();

    // The probe answers live first: the poll captures the session.
    probeGate.complete(SessionProbeResult.live);
    await tester.pump();
    await tester.pump();
    expect(loggedIn, 1);

    // Now the manual capture finishes and finds the session already taken.
    readGate.complete();
    await tester.pump();
    await tester.pump();

    expect(loggedIn, 1);
    // The session was found, so the manual path must not claim otherwise.
    expect(find.textContaining('No session found'), findsNothing);
  });

  testWidgets('the manual link survives a poll that fails to store', (
    tester,
  ) async {
    // The poll claims the session, but the keystore never answers: the claim
    // is still held when the user's tap reaches the detector. The poll's
    // write then fails and the claim comes back. The manual link must stay
    // usable - it is the only way in.
    final writeGate = Completer<void>();
    final storage = RecordingSecureStorage()
      ..failing = true
      ..gate = writeGate;
    final store = SessionStore(storage);
    final page = FakeLoginPage(sessionCookies: {'gspkauth': 'token'});
    var loggedIn = false;
    final probeGate = await pumpGatedProbe(
      tester,
      page: page,
      onLoggedIn: () => loggedIn = true,
      sessionStore: store,
    );

    // A tick reads the jar and waits for the site's answer.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(page.reads, 1);

    // The user taps the link; its read of the jar waits.
    final readGate = Completer<void>();
    page.gate = readGate;
    await tester.tap(find.text("I've signed in"));
    await tester.pump();
    expect(page.reads, 2);

    // The site says the session is live: the poll claims it.
    probeGate.complete(SessionProbeResult.live);
    await tester.pump();

    // The user's read returns: the poll already holds the session.
    readGate.complete();
    await tester.pump();
    await tester.pump();

    // The poll's write fails: it gives the claim back.
    writeGate.complete();
    await tester.pump();
    await tester.pump();

    expect(loggedIn, false);

    // The link must still work.
    final link = tester.widget<TextButton>(
      find.widgetWithText(TextButton, "I've signed in"),
    );
    expect(link.onPressed, isNotNull);
  });

  testWidgets('a captured session stops the polling', (tester) async {
    var probes = 0;
    await pumpLogin(
      tester,
      page: FakeLoginPage(sessionCookies: {'gspkauth': 'token'}),
      onLoggedIn: () {},
      probe: (cookies, userAgent) async {
        probes++;
        return SessionProbeResult.live;
      },
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(probes, 1);

    // The app is on the map: it must not keep asking the site.
    await tester.pump(const Duration(seconds: 12));
    expect(probes, 1);
  });

  testWidgets('the poll stops when the screen goes away', (tester) async {
    var probes = 0;
    await pumpLogin(
      tester,
      page: FakeLoginPage(sessionCookies: {'gspkauth': 'token'}),
      onLoggedIn: () {},
      probe: (cookies, userAgent) async {
        probes++;
        return SessionProbeResult.notLive;
      },
    );

    await tester.pump(const Duration(seconds: 1));
    expect(probes, 1);

    // The screen is gone: the timer must not keep asking the site.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    expect(probes, 1);
  });

  testWidgets('a jar that cannot be read does not break the screen', (
    tester,
  ) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(fails: true),
      onLoggedIn: () => loggedIn = true,
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(loggedIn, false);
    expect(tester.takeException(), isNull);
  });
}
