import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
/// Capture is explicit — the "Signed In!" button — because the site's login
/// flow offers no completion callback. The WebView's cookies and its
/// User-Agent existing at that moment are handed to the [SessionStore], and a
/// capture without the login marker is rejected up front with a message.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.sessionStore,
    required this.onLoggedIn,
    this.loginPage,
  });

  final SessionStore sessionStore;
  final VoidCallback onLoggedIn;

  /// The login page; production uses the real WebView.
  final LoginPage? loginPage;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final LoginPage _page;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _page = widget.loginPage ?? WebViewLoginPage();
  }

  Future<void> _capture() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final relevant = await _page.cookies();
      if (kDebugMode) {
        debugPrint(
          'LOGIN-DEBUG capture: ${relevant.length} site cookie(s), names: '
          '${relevant.keys.join(', ')}; '
          'gspkauth: ${relevant.containsKey('gspkauth') ? 'present' : 'absent'}',
        );
      }
      if (relevant.isEmpty || !SessionStore.hasLoginMarker(relevant)) {
        if (mounted) {
          setState(() => _busy = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                relevant.isEmpty
                    ? 'No session found — sign in to geocaching.com first'
                    : 'No session found (${relevant.length} site cookies, '
                          'no auth cookie) — sign in to geocaching.com first',
              ),
            ),
          );
        }
        return;
      }
      final userAgent = await _page.userAgent();
      if (userAgent != null && userAgent.isNotEmpty) {
        await widget.sessionStore.saveUserAgent(userAgent);
      }
      await widget.sessionStore.save(relevant);
      if (mounted) widget.onLoggedIn();
    } on Exception {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cookie capture failed — try again')),
        );
      }
    }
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
              onPressed: _busy ? null : _page.reload,
              child: const Text('Reload page'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _busy ? null : _capture,
              child: const Text('Signed In!'),
            ),
          ],
        ),
      ),
      body: _page.widget(),
    );
  }
}
