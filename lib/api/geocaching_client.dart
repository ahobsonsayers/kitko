import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:geocache/api/cache.dart';
import 'package:geocache/api/coordinate_parser.dart';
import 'package:geocache/auth/session_probe.dart';
import 'package:geocache/auth/session_store.dart';
import 'package:html/parser.dart' as html_parser;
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

/// One answer from the site's search: the caches and how many exist in total.
class SearchPage {
  const SearchPage({required this.caches, required this.total});

  final List<Cache> caches;
  final int total;
}

/// The signed-in user as the website reports them.
class UserProfile {
  const UserProfile({required this.username, this.avatarUrl});

  final String username;
  final String? avatarUrl;
}

/// A GC code that cannot be turned into a cache (missing, premium, or an
/// unreadable page).
class CacheLookupException implements Exception {
  CacheLookupException(this.message);

  final String message;

  @override
  String toString() => message;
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
    final page = await _searchPage(
      _searchUri(lat: lat, lon: lon, box: box, take: take),
    );
    return page.caches;
  }

  /// Searches cache names around [lat],[lon], with no viewport limit.
  Future<SearchPage> searchByName({
    required String query,
    required double lat,
    required double lon,
    int take = 50,
    int skip = 0,
  }) => _searchPage(
    _searchUri(lat: lat, lon: lon, cn: query, take: take, skip: skip),
  );

  /// The caches this user found, newest first.
  Future<SearchPage> foundCaches({
    required String username,
    int take = 50,
    int skip = 0,
  }) => _searchPage(
    _searchUri(
      fb: username,
      hf: '0',
      sa: true,
      sort: 'foundDate',
      asc: false,
      take: take,
      skip: skip,
    ),
  );

  /// The caches this user hid, newest first.
  Future<SearchPage> ownedCaches({
    required String username,
    int take = 50,
    int skip = 0,
  }) => _searchPage(
    _searchUri(
      hb: username,
      sa: true,
      sort: 'placeDate',
      asc: false,
      take: take,
      skip: skip,
    ),
  );

  /// The caches this user logged a Did Not Find on.
  Future<SearchPage> dnfCaches({
    required String username,
    int take = 50,
    int skip = 0,
  }) => _searchPage(
    _searchUri(
      nfb: username,
      sa: true,
      sort: 'foundDate',
      asc: false,
      take: take,
      skip: skip,
    ),
  );

  Uri _searchUri({
    double? lat,
    double? lon,
    SearchBox? box,
    String? cn,
    String? fb,
    String? hb,
    String? nfb,
    String? hf,
    bool sa = false,
    int take = 500,
    int skip = 0,
    String sort = 'distance',
    bool asc = true,
  }) => Uri.parse('$_base$_searchPath').replace(
    queryParameters: {
      if (lat != null && lon != null) 'origin': '$lat,$lon',
      if (box != null) 'box': box.queryValue,
      if (box != null) 'rad': _rad,
      'cn': ?cn,
      'fb': ?fb,
      'hb': ?hb,
      'nfb': ?nfb,
      'hf': ?hf,
      if (sa) 'sa': '1',
      'take': '$take',
      'skip': '$skip',
      'sort': sort,
      'asc': '$asc',
      'app': 'geocache',
    },
  );

  Future<SearchPage> _searchPage(Uri uri) async {
    var response = await _search(uri);
    // A cached token can go stale while the website session is still fine:
    // refresh it once and retry before giving up.
    if (_authFailed(response.statusCode)) {
      _token = null;
      response = await _search(uri);
      if (_authFailed(response.statusCode)) {
        _token = null;
        throw SessionExpiredException();
      }
    }
    _checkStatus(response);
    return _parsePage(response.body);
  }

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

  /// The signed-in user's name and avatar.
  ///
  /// The site answers with a JS assignment, not JSON; an anonymous response is
  /// still a 200, so `isLoggedIn` decides whether the session is alive.
  Future<UserProfile> profile() async {
    final response = await _client
        .get(
          Uri.parse('$_base/play/serverparameters/params'),
          headers: await _headers(),
        )
        .timeout(_timeout);
    _checkStatus(response);
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    final start = body.indexOf('{');
    final end = body.lastIndexOf('}');
    if (start < 0 || end <= start) throw SearchFailedException(-1);
    final Object? decoded;
    try {
      decoded = jsonDecode(body.substring(start, end + 1));
    } on FormatException {
      throw SearchFailedException(-1);
    }
    if (decoded is! Map<String, dynamic>) throw SearchFailedException(-1);
    final user = decoded['user:info'];
    if (user is! Map<String, dynamic> || user['isLoggedIn'] != true) {
      throw SessionExpiredException();
    }
    final username = user['username'];
    if (username is! String || username.isEmpty) {
      throw SessionExpiredException();
    }
    final avatar = user['avatarUrl'];
    return UserProfile(
      username: username,
      avatarUrl: _normalizeAvatar(avatar is String ? avatar : null),
    );
  }

  /// Resolves a GC code to a cache.
  ///
  /// The JSON search is tried first; if it does not know the code, the cache
  /// page is read the same way the site presents it.
  Future<Cache> lookupCode(String code, {double? lat, double? lon}) async {
    final normalized = code.trim().toUpperCase();
    if (!isGcCode(normalized)) {
      throw CacheLookupException('"$code" is not a GC code');
    }
    try {
      final page = await _searchPage(
        _searchUri(cn: normalized, lat: lat, lon: lon, take: 5),
      );
      for (final cache in page.caches) {
        if (cache.geocode.toUpperCase() == normalized) return cache;
      }
    } on SessionExpiredException {
      rethrow;
    } on RateLimitedException {
      rethrow;
    } on Object {
      // The search could not answer: the cache page is the fallback.
    }
    return _lookupCodePage(normalized);
  }

  Future<Cache> _lookupCodePage(String code) async {
    final response = await _client
        .get(
          Uri.parse('$_base/geocache/$code')
              .replace(queryParameters: {'decrypt': 'y'}),
          headers: await _headers(),
        )
        .timeout(_timeout);
    if (response.statusCode == 404) {
      throw CacheLookupException('No cache with code $code');
    }
    _checkStatus(response);

    final document = html_parser.parse(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (document.querySelector('.lock-icon') != null) {
      throw CacheLookupException('Cache $code is for Premium members only');
    }
    final name =
        document.querySelector('#ctl00_ContentBody_CacheName')?.text.trim() ??
        document.querySelector('h1.heading-3')?.text.trim();
    final coordinates = document.querySelector('#uxLatLon')?.text.trim();
    if (name == null ||
        name.isEmpty ||
        coordinates == null ||
        coordinates.isEmpty) {
      throw CacheLookupException('Could not read cache $code');
    }
    final ({double lat, double lon}) point;
    try {
      point = parseGcCoordinate(coordinates);
    } on FormatException {
      throw CacheLookupException('Could not read the coordinates of $code');
    }
    final typeHrefs = <String?>[
      for (final use in document.querySelectorAll('use'))
        use.attributes['href'] ?? use.attributes['xlink:href'],
    ];
    final typeId = _typeIdFromIcon(typeHrefs);
    final pageCode = document.querySelector('.CoordInfoCode')?.text.trim();
    return Cache(
      geocode: pageCode == null || pageCode.isEmpty ? code : pageCode,
      name: name,
      typeId: typeId,
      typeName: Cache.types[typeId]?.name ?? 'Cache',
      lat: point.lat,
      lon: point.lon,
    );
  }

  static String? _normalizeAvatar(String? url) {
    if (url == null || url.isEmpty) return null;
    final large = url.replaceFirst('/avatar/', '/user/large/');
    if (large.startsWith('//')) return 'https:$large';
    if (large.startsWith('/')) return '$_base$large';
    return large;
  }

  static final _typeIcon = RegExp(r'cache-types\.svg#icon-([0-9a-f]+)');

  static int? _typeIdFromIcon(Iterable<String?> hrefs) {
    for (final href in hrefs) {
      if (href == null) continue;
      final match = _typeIcon.firstMatch(href);
      if (match == null) continue;
      final raw = match.group(1)!;
      final decimal = int.tryParse(raw);
      if (decimal != null && Cache.types.containsKey(decimal)) return decimal;
      final hex = int.tryParse(raw, radix: 16);
      if (hex != null && Cache.types.containsKey(hex)) return hex;
    }
    return null;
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

  /// Turns the common HTTP failures into the exceptions the UI knows.
  void _checkStatus(http.Response response) {
    if (_authFailed(response.statusCode)) throw SessionExpiredException();
    if (response.statusCode == 429) {
      throw RateLimitedException(_retryAfter(response));
    }
    if (response.statusCode != 200) {
      throw SearchFailedException(response.statusCode);
    }
  }

  /// Skips anything unusable: non-map payloads, elements without code or
  /// without parseable coordinates ([Cache.fromJson] rejects those), and
  /// repeated codes. A broken element or drifted shape must never crash —
  /// worst case it returns fewer or no pins.
  SearchPage _parsePage(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      return const SearchPage(caches: [], total: 0);
    }
    if (json is! Map<String, dynamic>) {
      return const SearchPage(caches: [], total: 0);
    }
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
    final rawTotal = json['total'];
    final total = rawTotal is num && rawTotal.isFinite
        ? rawTotal.toInt()
        : caches.length;
    return SearchPage(caches: caches, total: total);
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
