import 'package:flutter/foundation.dart';
import 'package:geocache/auth/session_probe.dart';
import 'package:geocache/auth/session_store.dart';

/// Watches the login page's cookie jar and captures the first live session.
///
/// The website offers no login callback, so the jar is polled: when the
/// login cookie appears, the site's token endpoint is asked whether the
/// session is really live (the rule the site uses — never trust the cookie,
/// ask the server).
///
/// The capture happens exactly once. The claim lives here rather than in the
/// screen because this is where the session is stored: a second store would
/// overwrite the first with an older jar.
class LoginDetector {
  LoginDetector({
    required this.sessionStore,
    required this.readCookies,
    required this.readUserAgent,
    required this.probe,
    this.reProbeAfter = const Duration(seconds: 10),
    this.unknownRetryAfter = const Duration(seconds: 3),
  });

  final SessionStore sessionStore;
  final Future<Map<String, String>> Function() readCookies;
  final Future<String?> Function() readUserAgent;
  final SessionProbe probe;

  /// How long to wait before asking again about a jar the site refused.
  final Duration reProbeAfter;

  /// How long to wait before asking again when the site could not be
  /// reached. Shorter than [reProbeAfter], because the site being down is
  /// not an answer about the session — but not zero, or an unreachable site
  /// would be asked once a second for as long as the screen is open.
  final Duration unknownRetryAfter;

  String? _lastMarker;
  DateTime? _lastProbeAt;
  SessionProbeResult? _lastResult;
  bool _captured = false;

  /// Whether a session has been captured.
  bool get captured => _captured;

  /// One poll of the login page's cookie jar.
  ///
  /// Captures the session and returns true when the site says it is live.
  Future<bool> poll() async {
    final Map<String, String> jar;
    try {
      jar = await readCookies();
    } on Exception {
      return false;
    }
    if (!SessionStore.hasLoginMarker(jar)) return false;

    final marker = jar['gspkauth'];
    if (marker == _lastMarker && !_dueForAnotherProbe()) return false;
    _lastMarker = marker;
    _lastProbeAt = DateTime.now();

    final userAgent = await _userAgent();
    SessionProbeResult result;
    try {
      result = await probe(jar, userAgent);
    } on Exception {
      result = SessionProbeResult.unknown;
    }
    _lastResult = result;
    if (result != SessionProbeResult.live) return false;
    return _capture(jar, userAgent);
  }

  /// Captures the jar as it stands, without asking the site.
  ///
  /// The escape hatch: the user says they are signed in, so the cookies are
  /// taken at their word. A jar that cannot be read, and a keystore that
  /// refuses the write, both throw — the caller has a human watching and
  /// must say why it failed, not claim there was nothing to capture.
  Future<bool> captureNow() async {
    final jar = await readCookies();
    if (!SessionStore.hasLoginMarker(jar)) return false;
    return _capture(jar, await _userAgent(), reportFailure: true);
  }

  Future<String?> _userAgent() async {
    try {
      return await readUserAgent();
    } on Exception {
      return null;
    }
  }

  /// Whether the unchanged jar may be probed again.
  bool _dueForAnotherProbe() {
    final at = _lastProbeAt;
    if (at == null) return true;
    final wait = _lastResult == SessionProbeResult.unknown
        ? unknownRetryAfter
        : reProbeAfter;
    return DateTime.now().difference(at) >= wait;
  }

  /// Stores the session, once.
  ///
  /// The claim is taken before the first await, so the poll and the manual
  /// link cannot both store. It is given back when the write fails, so a
  /// broken keystore does not lock the user out for good.
  ///
  /// [reportFailure] tells the write error to the caller: the manual capture
  /// has a human watching and must say why it failed, the poll runs
  /// unattended and must leave the screen usable.
  Future<bool> _capture(
    Map<String, String> jar,
    String? userAgent, {
    bool reportFailure = false,
  }) async {
    if (_captured) return false;
    _captured = true;
    try {
      _logCapture(jar);
      if (userAgent != null && userAgent.isNotEmpty) {
        await sessionStore.saveUserAgent(userAgent);
      }
      await sessionStore.save(jar);
      return true;
    } on Exception {
      _captured = false;
      if (reportFailure) rethrow;
      return false;
    }
  }

  /// What the capture stored, for the device log.
  void _logCapture(Map<String, String> jar) {
    if (!kDebugMode) return;
    debugPrint(
      'LOGIN-DEBUG capture: ${jar.length} site cookie(s), names: '
      '${jar.keys.join(', ')}; '
      'gspkauth: ${jar.containsKey('gspkauth') ? 'present' : 'absent'}',
    );
  }
}
