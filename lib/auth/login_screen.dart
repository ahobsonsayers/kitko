import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'login_detector.dart';
import 'session_probe.dart';
import 'session_store.dart';

/// The login page: the geocaching.com sign-in WebView and the session it
/// holds.
///
/// Abstract so the capture path can be exercised on the host; production
/// uses [WebViewLoginPage].
abstract class LoginPage {
  /// The page to show.
  Widget widget();

  /// The site's cookies, name→value.
  Future<Map<String, String>> cookies();

  /// The page's User-Agent.
  Future<String?> userAgent();

  /// Reload the page.
  void reload();
}

/// The production login page: the real WebView.
class WebViewLoginPage implements LoginPage {
  WebViewLoginPage() {
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(onPageFinished: (_) => _logCookieNames()),
      )
      ..loadRequest(Uri.parse(_loginUrl));
  }

  static const _loginUrl = 'https://www.geocaching.com/account/signin';
  static const _cookieDomain = 'https://www.geocaching.com';

  late final WebViewController _controller;

  @override
  Widget widget() => WebViewWidget(controller: _controller);

  @override
  void reload() => _controller.reload();

  @override
  Future<Map<String, String>> cookies() async {
    final cookies = await WebviewCookieManager().getCookies(_cookieDomain);
    // The jar is queried per URL, so the plugin returns the site's own
    // cookies only; on Android it fills in the URL host as the domain, so
    // there is nothing left to filter on.
    return {for (final c in cookies) c.name: c.value};
  }

  @override
  Future<String?> userAgent() => _controller.getUserAgent();

  void _logCookieNames() async {
    if (!kDebugMode) return;
    try {
      final cookies = await WebviewCookieManager().getCookies(_cookieDomain);
      debugPrint(
        'LOGIN-DEBUG cookie names: '
        '${cookies.map((c) => '${c.name}${c.domain?.isEmpty != false ? '' : ' ${c.domain}'}').join(', ')}',
      );
    } catch (_) {
      // Diagnostics only.
    }
  }
}

/// Logs the user in on the real geocaching.com website in a WebView.
///
/// The session is captured as soon as the site confirms it: the cookie jar is
/// polled, and the site's own token endpoint decides whether the cookies
/// really are a live session. The capture then hands them to the
/// [SessionStore] and returns the app to the map.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.sessionStore,
    required this.onLoggedIn,
    required this.probe,
    this.loginPage,
  });

  final SessionStore sessionStore;
  final VoidCallback onLoggedIn;

  /// Asks the site whether a candidate cookie set is a live session.
  final SessionProbe probe;

  /// The login page; production uses the real WebView.
  final LoginPage? loginPage;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final LoginPage _page;
  late final LoginDetector _detector;
  Timer? _poll;

  /// A probe is running. The next tick waits for it: the probe can take its
  /// whole timeout when the site cannot be reached.
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    _page = widget.loginPage ?? WebViewLoginPage();
    _detector = LoginDetector(
      sessionStore: widget.sessionStore,
      readCookies: _page.cookies,
      readUserAgent: _page.userAgent,
      probe: widget.probe,
    );
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// One look at the cookie jar: the site says the session is live, so take
  /// it and go back to the map.
  Future<void> _tick() async {
    if (_probing || _detector.captured) return;
    _probing = true;
    try {
      final live = await _detector.poll();
      if (!mounted || !live) return;
      _report();
    } finally {
      _probing = false;
    }
  }

  /// Tells the app that the user is signed in.
  ///
  /// Only the winning capture gets here: the detector's claim is taken
  /// before the session is stored, so a second report - a second pop, taking
  /// the app's home route with it - cannot happen.
  void _report() {
    _poll?.cancel();
    widget.onLoggedIn();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sign in'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload page',
            onPressed: _page.reload,
          ),
        ],
        // The hint belongs to the bar, above the site's page.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(32),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                'Page will auto-close after log in',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
      body: Column(children: [Expanded(child: _page.widget())]),
    );
  }
}
