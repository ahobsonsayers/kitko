import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/auth/login_screen.dart';
import 'package:geocache/auth/session_store.dart';

import 'support/in_memory_secure_storage.dart';

/// A login page that hands out a fixed session, standing in for the WebView.
class FakeLoginPage implements LoginPage {
  FakeLoginPage({
    this.sessionCookies = const {},
    this.sessionUserAgent,
    this.fails = false,
  });

  final Map<String, String> sessionCookies;
  final String? sessionUserAgent;
  final bool fails;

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
  void reload() {}
}

void main() {
  late InMemorySecureStorage storage;
  late SessionStore session;

  setUp(() {
    storage = InMemorySecureStorage();
    session = SessionStore(storage);
  });

  Future<void> pumpLogin(
    WidgetTester tester, {
    required LoginPage page,
    required VoidCallback onLoggedIn,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(
          sessionStore: session,
          onLoggedIn: onLoggedIn,
          loginPage: page,
        ),
      ),
    );
    await tester.pump();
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

    await tester.tap(find.text('Signed In!'));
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

    await tester.tap(find.text('Signed In!'));
    await tester.pump();
    await tester.pump();

    expect(loggedIn, false);
    expect(await session.cookies(), isEmpty);
    expect(await session.userAgent(), isNull);
    expect(find.textContaining('No session found'), findsOneWidget);
  });

  testWidgets('an empty cookie jar is reported, not stored', (tester) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(),
      onLoggedIn: () => loggedIn = true,
    );

    await tester.tap(find.text('Signed In!'));
    await tester.pump();
    await tester.pump();

    expect(loggedIn, false);
    expect(await session.cookies(), isEmpty);
    expect(find.textContaining('No session found'), findsOneWidget);
  });

  testWidgets('a failed capture is reported, not crashed', (tester) async {
    var loggedIn = false;

    await pumpLogin(
      tester,
      page: FakeLoginPage(fails: true),
      onLoggedIn: () => loggedIn = true,
    );

    await tester.tap(find.text('Signed In!'));
    await tester.pump();
    await tester.pump();

    expect(loggedIn, false);
    expect(await session.cookies(), isEmpty);
    expect(find.textContaining('Cookie capture failed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
