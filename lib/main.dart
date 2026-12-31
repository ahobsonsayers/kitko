import 'dart:async';

import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/auth/login_screen.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:kitko/auth/welcome_screen.dart';
import 'package:kitko/home_shell.dart';
import 'package:kitko/log/log_draft_store.dart';
import 'package:kitko/map/map_screen.dart';
import 'package:kitko/map/map_view_store.dart';
import 'package:kitko/search/search_history_store.dart';
import 'package:kitko/theme/app_theme.dart';
import 'package:kitko/theme/scroll_feel.dart';
import 'package:kitko/theme/theme_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Stardos Stencil',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'Merriweather',
    ], await rootBundle.loadString('assets/fonts/Merriweather-OFL.txt'));
  });
  const store = SharedPreferencesThemeStore();
  runApp(
    KitkoApp(
      viewStore: SharedPreferencesMapViewStore(),
      themeStore: store,
      initialThemeMode: await store.read(),
    ),
  );
}

typedef ClientBuilder = GeocachingClient Function(SessionStore session);

/// App shell: boots to the login screen or the map depending on a stored
/// session, and re-routes back to login when a session expires mid-use.
class KitkoApp extends StatefulWidget {
  /// Test seams; production uses the platform defaults.
  const KitkoApp({
    super.key,
    this.sessionGateway,
    this.clientBuilder,
    this.loginBuilder,
    this.positionStream,
    this.mapLayer,
    this.viewStore,
    this.themeStore,
    this.searchHistoryStore,
    this.clearCookies,
    this.clearImageCache,
    this.initialThemeMode = ThemeMode.system,
  });

  final SecureStorageGateway? sessionGateway;
  final ClientBuilder? clientBuilder;
  final LoginBuilder? loginBuilder;
  final PositionStream? positionStream;
  final Widget? mapLayer;
  final MapViewStore? viewStore;
  final ThemeStore? themeStore;
  final SearchHistoryStore? searchHistoryStore;

  /// Test seam for the WebView cookie store; production clears the real one.
  final Future<void> Function()? clearCookies;

  /// Test seam for clearing cached images; production empties the cache.
  final Future<void> Function()? clearImageCache;

  /// Read before the first frame so a stored dark theme never flashes light.
  final ThemeMode initialThemeMode;

  @override
  State<KitkoApp> createState() => _KitkoAppState();
}

class _KitkoAppState extends State<KitkoApp> {
  late final SessionStore _session;
  late final GeocachingClient _client;
  late final ThemeStore _themeStore;
  late final SearchHistoryStore _searchHistory;
  MapView? _initialView;
  late Future<bool> _hasSession;
  late ThemeMode _themeMode;
  bool _forceLogin = false;
  bool _clearing = false;
  bool _clearDrafts = false;

  static const _sessionClearPendingKey = 'auth.sessionClearPending';

  @override
  void initState() {
    super.initState();
    _session = SessionStore(
      widget.sessionGateway ?? FlutterSecureStorageGateway(),
    );
    _client = (widget.clientBuilder ?? (session) => GeocachingClient(session))(
      _session,
    );
    _themeStore = widget.themeStore ?? const SharedPreferencesThemeStore();
    _searchHistory =
        widget.searchHistoryStore ?? SharedPreferencesSearchHistoryStore();
    _themeMode = widget.initialThemeMode;
    _hasSession = _start();
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  /// A stored view is read before the map builds: the first frame is already
  /// the right place, never 0,0. An unreadable view is simply none.
  Future<bool> _start() async {
    final store = widget.viewStore;
    if (store != null) {
      try {
        _initialView = await store.read();
      } on Object {
        _initialView = null;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_sessionClearPendingKey) ?? false) {
      try {
        await _session.clear();
        await prefs.remove(_sessionClearPendingKey);
      } on Object {
        return false;
      }
    }
    return _session.isLoggedIn();
  }

  void _goToLogin({bool clearDrafts = false}) {
    if (_clearing) {
      if (clearDrafts) _clearDrafts = true;
      return;
    }
    _clearDrafts = clearDrafts;
    _client.resetSession();
    setState(() {
      _forceLogin = true;
      _clearing = true;
    });
    unawaited(_clearSession());
  }

  void _sessionExpired() => _goToLogin();

  void _logout() => _goToLogin(clearDrafts: true);

  /// Stale cookies and history must not survive; a new login waits for this
  /// cleanup so it cannot race it. Explicit logout also clears saved drafts.
  Future<void> _clearSession() async {
    try {
      await _ignore(_client.waitForCookieWrites);
      await _clearStoredSession();
      await _ignore(_searchHistory.clear);
      await _drainDrafts();
      final clearCookies =
          widget.clearCookies ?? WebviewCookieManager().clearCookies;
      await _ignore(clearCookies);
      final clearView =
          widget.viewStore?.clear ?? SharedPreferencesMapViewStore().clear;
      await _ignore(clearView);
      final clearImages = widget.clearImageCache ?? _clearImageCache;
      await _ignore(clearImages);
      await _drainDrafts();
    } finally {
      _initialView = null;
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _clearImageCache() async {
    await DefaultCacheManager().emptyCache();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  Future<void> _clearStoredSession() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_sessionClearPendingKey, true);
    } on Object {
      prefs = null;
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _session.clear();
        try {
          await prefs?.remove(_sessionClearPendingKey);
        } on Object {
          // Marker removal is best effort; a new login clears it too.
        }
        return;
      } on Object {
        // Retry once; the marker stays so the next boot clears first.
      }
    }
  }

  Future<void> _drainDrafts() async {
    while (_clearDrafts) {
      _clearDrafts = false;
      await _ignore(SharedPreferencesLogDraftStore().clearAll);
    }
  }

  Future<void> _ignore(Future<void> Function() action) async {
    try {
      await action();
    } on Object {
      // Cleanup is best effort and must not block the re-login route.
    }
  }

  void _setThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
    _themeStore.save(mode).ignore();
  }

  void _loggedIn() {
    unawaited(_ignore(_clearSessionClearPending));
    setState(() {
      _forceLogin = false;
      _hasSession = Future.value(true);
    });
  }

  Future<void> _clearSessionClearPending() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionClearPendingKey);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kitko',
      // One fling curve for the map, the card and every list.
      scrollBehavior: const AppScrollBehavior(),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en')],
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: _themeMode,
      // Switching the scheme repaints the whole map: interpolate nothing.
      themeAnimationStyle: AnimationStyle.noAnimation,
      home: FutureBuilder<bool>(
        future: _hasSession,
        // A stored session decides the first screen; while unread, neither.
        builder: (context, snapshot) {
          if (!snapshot.hasData && !snapshot.hasError) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          // An unreadable session is no session: show the welcome screen
          // instead of spinning forever.
          if (_forceLogin || snapshot.hasError || !snapshot.data!) {
            if (_clearing) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            return WelcomeScreen(
              sessionStore: _session,
              onLoggedIn: _loggedIn,
              loginBuilder:
                  widget.loginBuilder ??
                  (context, session, onLoggedIn) => LoginScreen(
                    sessionStore: session,
                    onLoggedIn: onLoggedIn,
                    probe: _client.probeSession,
                  ),
            );
          }
          return HomeShell(
            client: _client,
            themeMode: _themeMode,
            onThemeModeChanged: _setThemeMode,
            onSessionExpired: _sessionExpired,
            onLogout: _logout,
            positionStream: widget.positionStream,
            mapLayer: widget.mapLayer,
            initialView: _initialView,
            viewStore: widget.viewStore,
            searchHistoryStore: _searchHistory,
          );
        },
      ),
    );
  }
}
