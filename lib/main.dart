import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/auth/login_screen.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:geocache/auth/welcome_screen.dart';
import 'package:geocache/home_shell.dart';
import 'package:geocache/map/map_screen.dart';
import 'package:geocache/map/map_view_store.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';

void main() => runApp(GeocacheApp(viewStore: SharedPreferencesMapViewStore()));

typedef ClientBuilder = GeocachingClient Function(SessionStore session);

/// App shell: boots to the login screen or the map depending on a stored
/// session, and re-routes back to login when a session expires mid-use.
class GeocacheApp extends StatefulWidget {
  /// Test seams; production uses the platform defaults.
  const GeocacheApp({
    super.key,
    this.sessionGateway,
    this.clientBuilder,
    this.loginBuilder,
    this.positionLoader,
    this.tileProvider,
    this.viewStore,
  });

  final SecureStorageGateway? sessionGateway;
  final ClientBuilder? clientBuilder;
  final LoginBuilder? loginBuilder;
  final PositionLoader? positionLoader;
  final TileProvider? tileProvider;
  final MapViewStore? viewStore;

  @override
  State<GeocacheApp> createState() => _GeocacheAppState();
}

class _GeocacheAppState extends State<GeocacheApp> {
  /// The app's own green: the Traditional-cache pin, seeded into Material so
  /// primary actions and selection follow the map instead of a framework
  /// default.
  static const brandSeed = Color(0xFF388E3C);

  late final SessionStore _session;
  late final GeocachingClient _client;
  MapView? _initialView;
  late Future<bool> _hasSession;
  bool _forceLogin = false;

  @override
  void initState() {
    super.initState();
    _session = SessionStore(
      widget.sessionGateway ?? FlutterSecureStorageGateway(),
    );
    _client = (widget.clientBuilder ?? (session) => GeocachingClient(session))(
      _session,
    );
    _hasSession = _start();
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
    return _session.isLoggedIn();
  }

  void _goToLogin() {
    // Stale cookies must not survive: a login on a dead-cookie WebView
    // would immediately "succeed" and loop back to the map. Best-effort,
    // not awaited.
    () async {
      try {
        await _session.clear();
      } on Exception {
        // Storage failure must not block the re-login route.
      }
      try {
        await WebviewCookieManager().clearCookies();
      } on Exception {
        // Same for the platform channel (unavailable on host tests).
      }
    }();
    setState(() => _forceLogin = true);
  }

  void _loggedIn() => setState(() {
    _forceLogin = false;
    _hasSession = Future.value(true);
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'geocache',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: brandSeed)),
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
            onSessionExpired: _goToLogin,
            onLogout: _goToLogin,
            positionLoader: widget.positionLoader,
            tileProvider: widget.tileProvider,
            initialView: _initialView,
            viewStore: widget.viewStore,
          );
        },
      ),
    );
  }
}
