import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/account/settings_screen.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:kitko/auth/welcome_screen.dart';
import 'package:kitko/home_shell.dart';
import 'package:kitko/log/log_draft_store.dart';
import 'package:kitko/main.dart';
import 'package:kitko/main.dart' as app;
import 'package:kitko/map/cache_pin.dart';
import 'package:kitko/map/map_screen.dart';
import 'package:kitko/search/search_history_store.dart';
import 'package:kitko/theme/scroll_feel.dart';
import 'package:kitko/theme/theme_store.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_view_store.dart';
import 'support/in_memory_secure_storage.dart';
import 'support/mock_client.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('app boots to the map and renders pins for a stored session', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});

    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse();
        }
        return Response(_fixtureCacheBody, 200);
      }),
    );

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
      ),
    );
    // Let the app shell and the map mount before the debounce window.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).scrollBehavior,
      isA<AppScrollBehavior>(),
    );
    expect(find.byKey(const ValueKey('pin-GCZ1APP')), findsOneWidget);
  });

  testWidgets('session expiry routes to login; re-login returns to the map', (
    tester,
  ) async {
    var cookieClears = 0;
    var searchStatus = 401;
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'dead'});
    await SharedPreferencesSearchHistoryStore().save(['Bristol']);
    await SharedPreferencesLogDraftStore().write(
      'GC12345',
      SavedLogDraft(
        typeId: 2,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'old draft',
      ),
    );

    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse();
        }
        return Response(_fixtureCacheBody, searchStatus);
      }),
    );

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        clearCookies: () async {
          cookieClears++;
        },
        clearImageCache: () async {},
        loginBuilder: (context, _, onLoggedIn) =>
            TextButton(onPressed: onLoggedIn, child: const Text('STUB-LOGIN')),
      ),
    );
    // Let the app shell and the map mount before the debounce window.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    // Map tried to load with a dead session → welcome, then login.
    expect(find.text('Log in to Geocaching'), findsOneWidget);
    await tester.tap(find.text('Log in to Geocaching'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(
      cookieClears,
      1,
      reason: 'expiry cleanup must clear the WebView cookies',
    );
    expect(find.text('STUB-LOGIN'), findsOneWidget);
    expect(gateway.data['gc_session_cookies'] ?? '', isEmpty);
    expect(await SharedPreferencesSearchHistoryStore().read(), isEmpty);
    expect(await SharedPreferencesLogDraftStore().read('GC12345'), isNotNull);

    searchStatus = 200;
    await tester.tap(find.text('STUB-LOGIN'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('STUB-LOGIN'), findsNothing);
    expect(find.byKey(const ValueKey('pin-GCZ1APP')), findsOneWidget);
  });

  testWidgets('logout waits for cleanup before offering sign-in', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'dead'});
    final history = _GatedHistoryStore();
    var cookieClears = 0;
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse();
        }
        return Response(_fixtureCacheBody, 401);
      }),
    );

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        searchHistoryStore: history,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        clearCookies: () async {
          cookieClears++;
        },
        clearImageCache: () async {},
        loginBuilder: (context, _, onLoggedIn) =>
            TextButton(onPressed: onLoggedIn, child: const Text('STUB-LOGIN')),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Log in to Geocaching'), findsNothing);
    history.gate.complete();
    await tester.pump();
    await tester.pump();

    expect(
      cookieClears,
      1,
      reason: 'expiry cleanup must clear the WebView cookies',
    );
    expect(find.text('Log in to Geocaching'), findsOneWidget);
  });

  testWidgets('with no session the app shows the welcome screen first', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final client = GeocachingClient(
      SessionStore(gateway),
      client: MockClient((request) async => Response('', 200)),
    );

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        loginBuilder: (context, _, onLoggedIn) =>
            TextButton(onPressed: onLoggedIn, child: const Text('STUB-LOGIN')),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Log in to Geocaching'), findsOneWidget);
    expect(find.byType(MapScreen), findsNothing);
  });

  testWidgets('a failing session read lands on the welcome screen', (
    tester,
  ) async {
    final gateway = FailingSecureStorage();

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (session) => GeocachingClient(
          session,
          client: MockClient((request) async => Response('', 200)),
        ),
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Log in to Geocaching'), findsOneWidget);
  });

  testWidgets('a session read that never answers lands on the welcome screen', (
    tester,
  ) async {
    final gateway = NeverCompletingSecureStorage();

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (session) => GeocachingClient(
          session,
          client: MockClient((request) async => Response('', 200)),
        ),
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
      ),
    );
    await tester.pump();

    // The read is still pending: the boot screen spins.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // The read is bounded: past the timeout there is no session.
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Log in to Geocaching'), findsOneWidget);
  });

  testWidgets('a stored view opens the map there before a fix', (tester) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse();
        }
        return Response(_fixtureCacheBody, 200);
      }),
    );

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        // A fix that never arrives must not move the map off the stored view.
        positionStream: () => const Stream<PositionFix>.empty(),
        mapLayer: const SizedBox.shrink(),
        viewStore: FakeViewStore((lat: 48.86, lon: 2.35)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.initialCenter, const LatLng(48.86, 2.35));
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the scheme is seeded from the map green, not Flutter violet', (
    tester,
  ) async {
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    await tester.pump();

    final theme = Theme.of(tester.element(find.byType(WelcomeScreen)))
        .colorScheme;
    expect(theme.primary, isNot(const Color(0xFF6750A4)));
    expect(
      theme.primary,
      ColorScheme.fromSeed(seedColor: const Color(0xFF388E3C)).primary,
    );
  });

  testWidgets('the welcome hero is the logo and the joke stays', (
    tester,
  ) async {
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    await tester.pump();

    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.byIcon(Icons.travel_explore), findsNothing);
    expect(find.text('Gotta Cache \u2019em All!'), findsOneWidget);
    expect(find.text('Kitko'), findsOneWidget);
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'Kitko');
  });

  testWidgets('the welcome screen animates in and ends visible', (
    tester,
  ) async {
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    await tester.pump();

    final fade = tester.widget<FadeTransition>(
      find.byKey(const ValueKey('welcome-mark')),
    );
    expect(fade.opacity.value, 0);
    await tester.pump(const Duration(milliseconds: 900));
    expect(fade.opacity.value, 1);
  });

  testWidgets('the welcome screen skips the entrance when animations are off', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    await tester.pump();

    final fade = tester.widget<FadeTransition>(
      find.byKey(const ValueKey('welcome-mark')),
    );
    expect(fade.opacity.value, 1);
  });

  testWidgets('the welcome screen fits a short landscape window', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2.625;
    tester.view.physicalSize = const Size(2400, 1080);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    await tester.pump(const Duration(milliseconds: 900));

    expect(tester.takeException(), isNull);
  });

  testWidgets('the welcome pin is the theme primary green', (tester) async {
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    await tester.pump();
    final lightPin = tester.widget<PinMark>(find.byType(PinMark));
    final lightScheme = Theme.of(tester.element(find.byType(PinMark)))
        .colorScheme;
    expect(lightPin.color, lightScheme.primary);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: InMemorySecureStorage(),
        initialThemeMode: ThemeMode.dark,
      ),
    );
    await tester.pump();
    expect(
      Theme.of(tester.element(find.byType(WelcomeScreen))).brightness,
      Brightness.dark,
    );
    final darkPin = tester.widget<PinMark>(find.byType(PinMark));
    final darkScheme = Theme.of(tester.element(find.byType(PinMark)))
        .colorScheme;
    expect(darkPin.color, darkScheme.primary);
  });

  testWidgets('a stored dark theme boots dark', (tester) async {
    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: InMemorySecureStorage(),
        initialThemeMode: ThemeMode.dark,
      ),
    );
    await tester.pump();

    expect(
      Theme.of(tester.element(find.byType(WelcomeScreen))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('with nothing stored the app follows the system', (tester) async {
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    await tester.pump();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );
  });

  testWidgets('boot applies the stored mode', (tester) async {
    SharedPreferences.setMockInitialValues({'theme.mode': 'dark'});

    await app.main();
    await tester.pump();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
      reason: 'main() reads the store before runApp',
    );
    // Let the session read's timeout elapse so no timer outlives the test.
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('choosing dark in settings turns the app dark', (tester) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) {
          return tokenResponse();
        }
        if (request.url.path.contains('serverparameters/params')) {
          return Response(
            '{"user:info":{"isLoggedIn":true,"username":"MapFan"}}',
            200,
          );
        }
        return Response(_fixtureCacheBody, 200);
      }),
    );
    final fake = FakeThemeStore(ThemeMode.system);

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        themeStore: fake,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
      Brightness.dark,
    );
    expect(
      tester
          .widget<SegmentedButton<ThemeMode>>(
            find.byType(SegmentedButton<ThemeMode>),
          )
          .selected,
      {ThemeMode.dark},
      reason: 'the control shows the mode it just set',
    );
    expect(fake.saved, ThemeMode.dark);
  });

  testWidgets('logging out forgets the session the client cached', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});
    await SharedPreferencesSearchHistoryStore().save(['Bristol']);
    await SharedPreferencesLogDraftStore().write(
      'GC12345',
      SavedLogDraft(
        typeId: 2,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'old draft',
      ),
    );
    final client = _SpyClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        if (request.url.path.contains('serverparameters/params')) {
          return Response(
            '{"user:info":{"isLoggedIn":true,"username":"MapFan"}}',
            200,
          );
        }
        return Response(_fixtureCacheBody, 200);
      }),
    );
    var cookieClears = 0;

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        clearCookies: () async {
          cookieClears++;
        },
        clearImageCache: () async {},
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(
      cookieClears,
      1,
      reason: 'logout cleanup must clear the WebView cookies',
    );
    expect(client.resets, 1, reason: 'the next sign-in must start clean');
    expect(await SharedPreferencesSearchHistoryStore().read(), isEmpty);
    expect(await SharedPreferencesLogDraftStore().read('GC12345'), isNull);
  });

  testWidgets('a failed cookie clear still shows the login screen', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        if (request.url.path.contains('serverparameters/params')) {
          return Response(
            '{"user:info":{"isLoggedIn":true,"username":"MapFan"}}',
            200,
          );
        }
        return Response(_fixtureCacheBody, 200);
      }),
    );
    var cookieClears = 0;

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        clearCookies: () async {
          cookieClears++;
          throw Exception('no cookie store');
        },
        clearImageCache: () async {},
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(cookieClears, 1, reason: 'logout attempts the cookie clear once');
    expect(find.text('Log in to Geocaching'), findsOneWidget);
  });

  testWidgets('logging out forgets the stored view and cached images', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});
    final viewStore = FakeViewStore((lat: 48.86, lon: 2.35));
    var cacheClears = 0;
    var cookieClears = 0;
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        if (request.url.path.contains('serverparameters/params')) {
          return Response(
            '{"user:info":{"isLoggedIn":true,"username":"MapFan"}}',
            200,
          );
        }
        return Response(_fixtureCacheBody, 200);
      }),
    );

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        viewStore: viewStore,
        clearCookies: () async {
          cookieClears++;
        },
        clearImageCache: () async {
          cacheClears++;
        },
        loginBuilder: (context, _, onLoggedIn) =>
            TextButton(onPressed: onLoggedIn, child: const Text('STUB-LOGIN')),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(viewStore.stored, isNull);
    expect(cacheClears, 1);
    expect(cookieClears, 1);

    await tester.tap(find.text('Log in to Geocaching'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.text('STUB-LOGIN'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    expect(
      tester.widget<HomeShell>(find.byType(HomeShell)).initialView,
      isNull,
    );
  });

  testWidgets('disposing the app closes its client once', (tester) async {
    final gateway = InMemorySecureStorage();
    final client = _SpyClient(
      SessionStore(gateway),
      client: MockClient((_) async => Response('', 200)),
    );

    await tester.pumpWidget(
      KitkoApp(sessionGateway: gateway, clientBuilder: (_) => client),
    );
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(client.closeCalls, 1);
  });

  testWidgets('duplicate session expiries share one cleanup', (tester) async {
    final gateway = RecordingSecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});
    var cookieClears = 0;
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response(_fixtureCacheBody, 200);
      }),
    );
    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        clearCookies: () async {
          cookieClears++;
        },
        clearImageCache: () async {},
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(HomeShell), findsOneWidget);

    final home = tester.widget<HomeShell>(find.byType(HomeShell));
    gateway.writes = 0;
    gateway.gate = Completer<void>();
    home.onSessionExpired();
    home.onSessionExpired();
    await tester.pump();
    gateway.gate!.complete();
    await tester.pump();
    await tester.pump();

    expect(gateway.writes, 2);
    expect(
      cookieClears,
      1,
      reason: 'duplicate expiries must share one cookie clear',
    );
    expect(find.text('Log in to Geocaching'), findsOneWidget);
  });

  testWidgets('logout during an expiry cleanup still clears drafts', (
    tester,
  ) async {
    final gateway = InMemorySecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'tok'});
    final history = _GatedHistoryStore();
    var cookieClears = 0;
    await SharedPreferencesLogDraftStore().write(
      'GC12345',
      SavedLogDraft(
        typeId: 2,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'old draft',
      ),
    );
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response(_fixtureCacheBody, 200);
      }),
    );
    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        searchHistoryStore: history,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        clearCookies: () async {
          cookieClears++;
        },
        clearImageCache: () async {},
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    final home = tester.widget<HomeShell>(find.byType(HomeShell));

    home.onSessionExpired();
    await tester.pump();
    home.onLogout();
    await tester.pump();
    history.gate.complete();
    await tester.pumpAndSettle();

    expect(
      cookieClears,
      1,
      reason: 'logout during expiry cleanup must clear cookies once',
    );
    expect(await SharedPreferencesLogDraftStore().read('GC12345'), isNull);
  });

  testWidgets('a failed session clear retries and the next boot stays out', (
    tester,
  ) async {
    final gateway = _FailFirstClearStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'dead'});
    gateway.failWrites = 2;
    var cookieClears = 0;
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response(_fixtureCacheBody, 200);
      }),
    );

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        clearCookies: () async {
          cookieClears++;
        },
        clearImageCache: () async {},
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    final home = tester.widget<HomeShell>(find.byType(HomeShell));

    home.onLogout();
    await tester.pumpAndSettle();

    expect(cookieClears, 1);
    expect(find.text('Log in to Geocaching'), findsOneWidget);
    expect(gateway.data['gc_session_cookies'] ?? '', isEmpty);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        'auth.sessionClearPending',
      ),
      isNot(true),
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (session) => GeocachingClient(
          session,
          client: MockClient((request) async => Response('', 200)),
        ),
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Log in to Geocaching'), findsOneWidget);
    expect(find.byType(HomeShell), findsNothing);
  });

  testWidgets('a new login clears a pending clear marker', (tester) async {
    final gateway = _FailFirstClearStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'dead'});
    gateway.failWrites = 8;
    var cookieClears = 0;
    final client = GeocachingClient(
      session,
      client: MockClient((request) async {
        if (request.url.path.contains('oauth/token')) return tokenResponse();
        return Response(_fixtureCacheBody, 200);
      }),
    );

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (_) => client,
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
        clearCookies: () async {
          cookieClears++;
        },
        clearImageCache: () async {},
        loginBuilder: (context, session, onLoggedIn) => TextButton(
          onPressed: () async {
            await session.save({'gspkauth': 'new'});
            onLoggedIn();
          },
          child: const Text('STUB-LOGIN'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    final home = tester.widget<HomeShell>(find.byType(HomeShell));

    home.onLogout();
    await tester.pumpAndSettle();

    expect(cookieClears, 1);
    expect(find.text('Log in to Geocaching'), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        'auth.sessionClearPending',
      ),
      isTrue,
    );

    gateway.failWrites = 0;
    await tester.tap(find.text('Log in to Geocaching'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.text('STUB-LOGIN'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    expect(
      (await SharedPreferences.getInstance()).getBool(
        'auth.sessionClearPending',
      ),
      isNot(true),
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (session) => GeocachingClient(
          session,
          client: MockClient((request) async {
            if (request.url.path.contains('oauth/token')) {
              return tokenResponse();
            }
            return Response(_fixtureCacheBody, 200);
          }),
        ),
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(HomeShell), findsOneWidget);
    expect(find.text('Log in to Geocaching'), findsNothing);
  });

  testWidgets('a pending session clear fails closed on boot', (tester) async {
    SharedPreferences.setMockInitialValues({'auth.sessionClearPending': true});
    final gateway = RecordingSecureStorage();
    final session = SessionStore(gateway);
    await session.save({'gspkauth': 'dead'});
    gateway.failing = true;

    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: gateway,
        clientBuilder: (session) => GeocachingClient(
          session,
          client: MockClient((request) async => Response('', 200)),
        ),
        positionStream: () =>
            Stream.value((lat: 51.45, lon: -2.59, at: DateTime.now())),
        mapLayer: const SizedBox.shrink(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Log in to Geocaching'), findsOneWidget);
    expect(find.byType(HomeShell), findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        'auth.sessionClearPending',
      ),
      isTrue,
    );
  });

  testWidgets('a theme change is not animated', (tester) async {
    await tester.pumpWidget(KitkoApp(sessionGateway: InMemorySecureStorage()));
    await tester.pump();

    expect(
      tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .themeAnimationStyle
          ?.duration,
      Duration.zero,
      reason: 'interpolating the scheme repaints the whole map frame by frame',
    );
  });

  testWidgets('system mode follows the OS switching to dark', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      KitkoApp(
        sessionGateway: InMemorySecureStorage(),
        initialThemeMode: ThemeMode.system,
      ),
    );
    await tester.pump();

    expect(
      Theme.of(tester.element(find.byType(WelcomeScreen))).brightness,
      Brightness.dark,
    );
  });
}

/// A theme store whose answer is fixed, recording what the app saves.
class FakeThemeStore implements ThemeStore {
  FakeThemeStore(this.mode);

  ThemeMode mode;
  ThemeMode? saved;

  @override
  Future<ThemeMode> read() async => mode;

  @override
  Future<void> save(ThemeMode value) async {
    saved = value;
    mode = value;
  }
}

class _FailFirstClearStorage implements SecureStorageGateway {
  final Map<String, String> data = {};
  int failWrites = 0;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    if (failWrites > 0) {
      failWrites--;
      throw Exception('write failed');
    }
    data[key] = value;
  }
}

class _SpyClient extends GeocachingClient {
  _SpyClient(super.session, {super.client});

  int resets = 0;
  int closeCalls = 0;

  @override
  void resetSession() {
    resets++;
    super.resetSession();
  }

  @override
  void close() {
    closeCalls++;
    super.close();
  }
}

class _GatedHistoryStore implements SearchHistoryStore {
  final gate = Completer<void>();

  @override
  Future<List<String>> read() async => [];

  @override
  Future<void> save(List<String> terms) async {}

  @override
  Future<void> clear() async {
    await gate.future;
  }
}

const _fixtureCacheBody = '''
{
  "total": 1,
  "results": [
    {
      "code": "GCZ1APP",
      "name": "Wiring Test Cache",
      "geocacheType": 2,
      "premiumOnly": false,
      "postedCoordinates": {"latitude": 51.45, "longitude": -2.59}
    }
  ]
}
''';
