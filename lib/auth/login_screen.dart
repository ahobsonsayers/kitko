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

  /// A probe is running. It does not block the manual capture: the probe can
  /// take its whole timeout when the site cannot be reached, and the escape
  /// hatch must stay usable while it does.
  bool _probing = false;

  /// The manual capture is running, so the buttons are greyed out.
  ///
  /// The screen owns this flag and clears it when the attempt ends. The
  /// detector's claim cannot stand in for it: the detector takes and gives
  /// back that claim without the screen being rebuilt, so a button state
  /// read from it can go stale.
  bool _capturing = false;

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

  /// The manual capture: the user says they are signed in, so the cookies
  /// are taken at their word.
  Future<void> _capture() async {
    if (_capturing || _detector.captured) return;
    setState(() => _capturing = true);
    try {
      final captured = await _detector.captureNow();
      if (!mounted) return;
      if (!captured) {
        // The poll may have taken the session while this one waited: it
        // reports the sign-in itself.
        final takenByPoll = _detector.captured;
        // The attempt is over either way, so the link must stay usable.
        setState(() => _capturing = false);
        if (takenByPoll) return;
        _notify('No session found — sign in to geocaching.com first');
        return;
      }
      _report();
    } on Exception {
      if (mounted) {
        setState(() => _capturing = false);
        _notify('Cookie capture failed — try again');
      }
    }
  }

  /// Tells the app that the user is signed in.
  ///
  /// Only the winning capture gets here: the detector's claim is taken
  /// before the session is stored, so a second report - a second pop, taking
  /// the app's home route with it - cannot happen.
  void _report() {
    _poll?.cancel();
    setState(() {});
    widget.onLoggedIn();
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in to geocaching.com')),
      bottomNavigationBar: BottomAppBar(
        child: Row(
          children: [
            const Spacer(),
            TextButton(
              onPressed: _capturing ? null : _page.reload,
              child: const Text('Reload page'),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _capturing ? null : _capture,
              child: const Text("I've signed in"),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Waiting for you to sign in on geocaching.com — this closes '
              'itself.',
              style: TextStyle(fontSize: 13),
            ),
          ),
          Expanded(child: _page.widget()),
        ],
      ),
    );
  }
}
