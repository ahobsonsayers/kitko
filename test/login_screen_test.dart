import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/auth/login_screen.dart';
import 'package:kitko/auth/session_probe.dart';
import 'package:kitko/auth/session_store.dart';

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

  /// How many times the page was asked to reload.
  int reloads = 0;

  @override
  Widget widget() => const SizedBox.shrink();

  @override
  Future<Map<String, String>> cookies() async {
    if (fails) throw Exception('no platform');
    return sessionCookies;
  }

  @override
  Future<String?> userAgent() async => sessionUserAgent;

  @override
  void reload() => reloads++;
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
    SessionProbe? probe,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(
          sessionStore: session,
          onLoggedIn: onLoggedIn,
          probe: probe ?? (cookies, userAgent) async => SessionProbeResult.live,
          loginPage: page,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the top bar says Sign in with no hint line', (tester) async {
    await pumpLogin(tester, page: FakeLoginPage(), onLoggedIn: () {});

    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Page will auto-close after log in'), findsNothing);
    expect(find.byType(BottomAppBar), findsNothing);
    expect(find.textContaining("I've signed in"), findsNothing);
  });

  testWidgets('the refresh icon reloads the page', (tester) async {
    final page = FakeLoginPage();

    await pumpLogin(tester, page: page, onLoggedIn: () {});

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();

    expect(page.reloads, 1);
  });

  testWidgets('a jar without the login marker is ignored', (tester) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(
        sessionCookies: {'__RequestVerificationToken': 't'},
        sessionUserAgent: 'TestUA/1.0',
      ),
      onLoggedIn: () => loggedIn = true,
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(loggedIn, false);
    expect(await session.cookies(), isEmpty);
    expect(await session.userAgent(), isNull);
  });

  testWidgets('a session that appears in the jar is captured without a tap', (
    tester,
  ) async {
    var loggedIn = false;
    final page = FakeLoginPage(sessionUserAgent: 'TestUA/1.0');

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
    expect(await session.userAgent(), 'TestUA/1.0');
  });

  testWidgets('a session the site refuses is not captured without a tap', (
    tester,
  ) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(sessionCookies: {'gspkauth': 'stale'}),
      onLoggedIn: () => loggedIn = true,
      probe: (cookies, userAgent) async => SessionProbeResult.notLive,
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(loggedIn, false);
    expect(await session.cookies(), isEmpty);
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
    await tester.pump();
    expect(probes, 1);

    // The screen is gone: the timer must not keep asking the site.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    expect(probes, 1);
  });

  testWidgets(
    'a probe that finishes after the screen closes does not sign in',
    (tester) async {
      var loggedIn = false;
      final probe = Completer<SessionProbeResult>();
      await pumpLogin(
        tester,
        page: FakeLoginPage(
          sessionCookies: {'gspkauth': 'late'},
          sessionUserAgent: 'TestUA/1.0',
        ),
        onLoggedIn: () => loggedIn = true,
        probe: (cookies, userAgent) => probe.future,
      );

      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      probe.complete(SessionProbeResult.live);
      await tester.pump();

      expect(loggedIn, isFalse);
      expect(await session.cookies(), isEmpty);
      expect(await session.userAgent(), isNull);
    },
  );

  group('isAllowedLoginUrl', () {
    for (final url in [
      'https://www.geocaching.com/account/signin',
      'https://geocaching.com/account/signin',
      'https://foo.geocaching.com/path',
    ]) {
      test('allows $url', () {
        expect(isAllowedLoginUrl(Uri.parse(url)), isTrue);
      });
    }

    for (final url in [
      'http://www.geocaching.com/account/signin',
      'https://geocaching.com.evil.example/',
      'https://evil.example/geocaching.com',
      'javascript:alert(1)',
      'about:blank',
    ]) {
      test('rejects $url', () {
        expect(isAllowedLoginUrl(Uri.parse(url)), isFalse);
      });
    }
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
