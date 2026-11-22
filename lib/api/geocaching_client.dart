import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:geocache/api/cache.dart';
import 'package:geocache/auth/session_probe.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:http/http.dart' as http;

/// Throws when the website session is refused — the UI listens for this to
/// route back to login.
class SessionExpiredException implements Exception {}

/// The viewport rectangle a map search is limited to (the site's API).
///
/// The site wants it as `maxLat,minLon,minLat,maxLon`.
class SearchBox {
  const SearchBox({
    required this.maxLat,
    required this.minLon,
    required this.minLat,
    required this.maxLon,
  });

  final double maxLat;
  final double minLon;
  final double minLat;
  final double maxLon;

  String get queryValue => '$maxLat,$minLon,$minLat,$maxLon';

  /// The same box around the same centre, with each span multiplied by
  /// [factor].
  ///
  /// A search asks for more than the visible area so panning inside it needs
  /// no new request. Latitude stops at the poles; longitude is left alone,
  /// because an over-range box only widens the answer.
  SearchBox expanded(double factor) {
    final halfLat = (maxLat - minLat) / 2 * factor;
    final halfLon = (maxLon - minLon) / 2 * factor;
    final lat = (maxLat + minLat) / 2;
    final lon = (maxLon + minLon) / 2;
    return SearchBox(
      maxLat: math.min(90, lat + halfLat),
      minLon: lon - halfLon,
      minLat: math.max(-90, lat - halfLat),
      maxLon: lon + halfLon,
    );
  }

  /// Whether [other] lies wholly inside this box.
  bool contains(SearchBox other) =>
      maxLat >= other.maxLat &&
      minLat <= other.minLat &&
      maxLon >= other.maxLon &&
      minLon <= other.minLon;
}

/// Calls the geocaching.com website search API using a web session.
///
/// Auth chain: session cookies → short-lived bearer token from
/// `/account/oauth/token` → `Authorization` header on the search call.
class GeocachingClient {
  GeocachingClient(
    this._session, {
    http.Client? client,
    this.probeTimeout = _defaultProbeTimeout,
  }) : _client = client ?? http.Client();

  static const _base = 'https://www.geocaching.com';
  static const _tokenPath = '/account/oauth/token';
  static const _searchPath = '/api/proxy/web/search/v2';

  /// Fallback for a login WebView that reported no User-Agent: still a
  /// named, attributable client, never dart:io's default.
  static const _fallbackUserAgent =
      'Mozilla/5.0 (Android 16; Mobile; rv:149.0) Gecko/149.0';

  /// The client name the site expects to repeat in the User-Agent token.
  /// Keep its version in step with pubspec.yaml.
  static const _clientName = 'geocache/1.0.0';

  /// A request that never gets an answer must not leave the map spinning.
  static const _timeout = Duration(seconds: 20);

  /// Retry-After fallback when the site sends none.
  static const _defaultRetryAfter = Duration(seconds: 60);

  /// The wait is clamped to this range: shorter hammers, longer stalls.
  static const _minRetryAfter = Duration(seconds: 5);
  static const _maxRetryAfter = Duration(seconds: 120);

  /// How long a session probe waits before it gives up on the site.
  static const _defaultProbeTimeout = Duration(seconds: 10);

  /// The radius the site expects next to a viewport box.
  static const _rad = '16000';

  final SessionStore _session;
  final http.Client _client;

  /// How long [probeSession] waits for the site to answer.
  final Duration probeTimeout;

  String? _token;

  /// Searches the caches inside a viewport.
  ///
  /// [lat],[lon] are the centre of the viewport and [box] its bounds: a map
  /// search answers with the caches inside that rectangle only, which keeps
  /// both the response and the number of pins on the map small.
  Future<List<Cache>> searchViewport({
    required double lat,
    required double lon,
    required SearchBox box,
    int take = 500,
  }) async {
    var response = await _search(_searchUri(lat, lon, take, box));
    // A cached token can go stale while the website session is still fine:
    // refresh it once and retry before giving up.
    if (_authFailed(response.statusCode)) {
      _token = null;
      response = await _search(_searchUri(lat, lon, take, box));
      if (_authFailed(response.statusCode)) {
        _token = null;
        throw SessionExpiredException();
      }
    }
    if (response.statusCode == 429) {
      throw RateLimitedException(_retryAfter(response));
    }
    if (response.statusCode != 200) {
      throw SearchFailedException(response.statusCode);
    }
    return _parseResults(response.body);
  }

  Uri _searchUri(double lat, double lon, int take, SearchBox box) =>
      Uri.parse('$_base$_searchPath').replace(
        queryParameters: {
          'origin': '$lat,$lon',
          'box': box.queryValue,
          'rad': _rad,
          'take': '$take',
          'skip': '0',
          'sort': 'distance',
          'asc': 'true',
          'app': 'geocache',
        },
      );

  Future<http.Response> _search(Uri uri) async {
    final headers = await _headers();
    final token = await _authorization(headers);
    return _client
        .get(uri, headers: {...headers, 'Authorization': token})
        .timeout(_timeout);
  }

  /// The header set an established third-party client sends: the User-Agent
  /// the login WebView was captured with plus the client name, and the
  /// client's own charset, language and XHR markers.
  Future<Map<String, String>> _headers() async =>
      _headersFor(await _session.cookies(), await _session.userAgent());

  /// The same header set for a *candidate* session: the cookies the login
  /// WebView holds right now, not the ones already stored.
  Map<String, String> _headersFor(
    Map<String, String> cookies,
    String? userAgent,
  ) {
    final headers = <String, String>{
      'User-Agent': '${userAgent ?? _fallbackUserAgent} $_clientName',
      'Accept-Charset': 'utf-8,iso-8859-1;q=0.8,utf-16;q=0.8,*;q=0.7',
      'Accept-Language': 'en-US,*;q=0.9',
      'X-Requested-With': 'XMLHttpRequest',
    };
    if (cookies.isNotEmpty) {
      headers['Cookie'] = cookies.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; ');
    }
    return headers;
  }

  /// Whether the website accepts [cookies] as a live session.
  ///
  /// The site's token endpoint is the authority: it issues a bearer token
  /// only for a real session.
  Future<SessionProbeResult> probeSession(
    Map<String, String> cookies,
    String? userAgent,
  ) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            Uri.parse('$_base$_tokenPath'),
            headers: _headersFor(cookies, userAgent),
          )
          .timeout(probeTimeout);
    } on Exception {
      // The site did not answer: the session's state is unknown.
      return SessionProbeResult.unknown;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      return SessionProbeResult.notLive;
    }
    if (response.statusCode != 200) return SessionProbeResult.unknown;
    return _isToken(response.body)
        ? SessionProbeResult.live
        : SessionProbeResult.notLive;
  }

  /// Whether the body is a token.
  ///
  /// A 200 is not proof on its own: an anonymous call is redirected to the
  /// sign-in page and comes back as 200 with HTML.
  static bool _isToken(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return false;
    }
    return decoded is Map<String, dynamic> &&
        decoded['access_token'] is String &&
        decoded['token_type'] is String;
  }

  /// How long the site asked us to wait. A missing or unreadable value falls
  /// back to a minute. The result stays inside 5–120 s: a hostile header can
  /// neither silence the app for an hour nor make it hammer.
  static Duration _retryAfter(http.Response response) {
    final raw = response.headers['retry-after']?.trim();
    final wait = raw == null ? null : _parseRetryAfter(raw);
    final seconds = (wait ?? _defaultRetryAfter).inSeconds;
    return Duration(
      seconds: seconds
          .clamp(_minRetryAfter.inSeconds, _maxRetryAfter.inSeconds)
          .toInt(),
    );
  }

  /// A header that is neither seconds nor an HTTP date has no delay.
  static Duration? _parseRetryAfter(String raw) {
    final seconds = int.tryParse(raw);
    if (seconds != null) return Duration(seconds: seconds);
    try {
      return HttpDate.parse(raw).difference(DateTime.now());
    } on Exception {
      return null;
    }
  }

  Future<String> _authorization(Map<String, String> headers) async {
    if (_token != null) return _token!;
    final response = await _client
        .get(Uri.parse('$_base$_tokenPath'), headers: headers)
        .timeout(_timeout);
    if (response.statusCode != 200) {
      if (response.statusCode == 429) {
        throw RateLimitedException(_retryAfter(response));
      }
      _token = null;
      // 401/403 = the session is dead; anything else is a server hiccup the
      // map can show, not a reason to log the user out.
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw SessionExpiredException();
      }
      throw SearchFailedException(response.statusCode);
    }
    final Object? json;
    try {
      json = jsonDecode(response.body);
    } on FormatException {
      throw SearchFailedException(-1);
    }
    if (json is! Map<String, dynamic>) {
      throw SearchFailedException(-1);
    }
    final tokenType = json['token_type'];
    final accessToken = json['access_token'];
    if (tokenType is! String || accessToken is! String) {
      throw SearchFailedException(-1);
    }
    _token = '$tokenType $accessToken';
    return _token!;
  }

  static bool _authFailed(int statusCode) =>
      statusCode == 401 || statusCode == 403;

  /// Skips anything unusable: non-map payloads, elements without code or
  /// without parseable coordinates ([Cache.fromJson] rejects those), and
  /// repeated codes. A broken element or drifted shape must never crash —
  /// worst case it returns fewer or no pins.
  List<Cache> _parseResults(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      return [];
    }
    if (json is! Map<String, dynamic>) return [];
    final raw = json['results'];
    final results = raw is List ? raw : const [];
    final caches = <Cache>[];
    final seen = <String>{};
    for (final entry in results) {
      if (entry is! Map<String, dynamic>) continue;
      if (entry['code'] is! String) continue;
      try {
        final cache = Cache.fromJson(entry);
        // Duplicate geocodes would give the map duplicate widget keys.
        if (!seen.add(cache.geocode)) continue;
        caches.add(cache);
      } on FormatException {
        continue;
      }
    }
    return caches;
  }
}

class SearchFailedException implements Exception {
  SearchFailedException(this.statusCode);

  final int statusCode;

  @override
  String toString() => statusCode < 0
      ? 'Search failed (invalid response)'
      : 'Search failed (HTTP $statusCode)';
}

/// The site is throttling us: wait [retryAfter] before asking again.
class RateLimitedException implements Exception {
  RateLimitedException(this.retryAfter);

  final Duration retryAfter;

  @override
  String toString() => 'Rate limited (retry after ${retryAfter.inSeconds}s)';
}
