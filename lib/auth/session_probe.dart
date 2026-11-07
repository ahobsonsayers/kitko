/// The website's answer to "are these cookies a live session?".
enum SessionProbeResult {
  /// The site issued a bearer token: the session works.
  live,

  /// The site refused the cookies: they are not a session.
  notLive,

  /// The site could not be reached: the answer is unknown.
  unknown,
}

/// Asks the website whether [cookies] are a live session.
///
/// [userAgent] is the login WebView's User-Agent; the site expects the same
/// identity the session was established with.
typedef SessionProbe = Future<SessionProbeResult> Function(
  Map<String, String> cookies,
  String? userAgent,
);
