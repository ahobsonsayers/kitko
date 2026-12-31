import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:kitko/api/cache.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_details_loader.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/cache_page_parser.dart';
import 'package:kitko/api/coordinate_parser.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/api/log_page_parser.dart';
import 'package:kitko/api/trackable.dart';
import 'package:kitko/api/user_profile.dart';
import 'package:kitko/app_version.dart';
import 'package:kitko/auth/session_probe.dart';
import 'package:kitko/auth/session_store.dart';
import 'package:geolocator/geolocator.dart';
import 'package:html/dom.dart' show Document, Element;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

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

  @override
  bool operator ==(Object other) =>
      other is SearchBox &&
      maxLat == other.maxLat &&
      minLon == other.minLon &&
      minLat == other.minLat &&
      maxLon == other.maxLon;

  @override
  int get hashCode => Object.hash(maxLat, minLon, minLat, maxLon);
}

/// One answer from the site's search: the caches and how many exist in total.
class SearchPage {
  const SearchPage({
    required this.caches,
    required this.total,
    this.logDates = const {},
    this.capped = false,
  });

  final List<Cache> caches;
  final int total;

  /// Whether the site left caches out of this answer: true when [total]
  /// exceeds the rows it sent.
  final bool capped;

  /// Raw My Logs date text keyed by GC code.
  final Map<String, String> logDates;
}

/// A GC code that cannot be turned into a cache (missing or an unreadable
/// page). A Premium lock page is not a failure: it yields a cache with no
/// coordinates.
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
class _CardCache {
  CacheDetails? details;
  List<CacheLog>? logs;
  List<CacheImage>? gallery;
}

class GeocachingClient implements CacheDetailsLoader, CacheLogger {
  GeocachingClient(
    this._session, {
    http.Client? client,
    this.probeTimeout = _defaultProbeTimeout,
    this.logDateTimeout = _defaultLogDateTimeout,
    this.now = DateTime.now,
  }) {
    _rawClient = client ?? http.Client();
    _client = _CookieSavingClient(
      _rawClient,
      _session,
      () => _sessionEpoch,
      _invalidateHeaders,
    );
  }

  static const _base = 'https://www.geocaching.com';
  static const _tokenPath = '/account/oauth/token';
  static const _searchPath = '/api/proxy/web/search/v2';
  static const _jsonAccept = 'application/json, text/javascript, */*; q=0.01';

  /// Fallback for a login WebView that reported no User-Agent: still a
  /// named, attributable client, never dart:io's default.
  static const _fallbackUserAgent =
      'Mozilla/5.0 (Android 16; Mobile; rv:149.0) Gecko/149.0';

  /// A request that never gets an answer must not leave the map spinning.
  static const _timeout = Duration(seconds: 20);

  /// Uploading a photo also waits on the site's own image processing.
  static const _photoTimeout = Duration(seconds: 60);

  /// Retry-After fallback when the site sends none.
  static const _defaultRetryAfter = Duration(seconds: 60);

  /// The wait is clamped to this range: shorter hammers, longer stalls.
  static const _minRetryAfter = Duration(seconds: 5);
  static const _maxRetryAfter = Duration(seconds: 120);

  /// How long a session probe waits before it gives up on the site.
  static const _defaultProbeTimeout = Duration(seconds: 10);

  /// Found dates are best-effort: the list must not wait on legacy HTML.
  static const _defaultLogDateTimeout = Duration(seconds: 6);

  /// The radius the site expects next to a viewport box.
  static const _rad = '16000';

  final SessionStore _session;
  late final http.Client _rawClient;
  late final _CookieSavingClient _client;

  /// How long [probeSession] waits for the site to answer.
  final Duration probeTimeout;

  /// How long found dates may delay the found list.
  final Duration logDateTimeout;

  /// Clock used for token expiry, injectable for tests.
  final DateTime Function() now;

  String? _token;

  /// When the cached bearer token stops being safe to reuse.
  DateTime? _tokenExpiry;

  /// Bumped on [resetSession] so stale work cannot write state back.
  int _sessionEpoch = 0;

  /// The account's profile, read once per session; the search row and the
  /// account hub must not read it twice.
  UserProfile? _cachedProfile;

  /// Session headers are cached per session and refreshed on cookie changes.
  Map<String, String> _cachedCookies = const {};
  String? _cachedUserAgent;
  bool _headersLoaded = false;
  Future<void>? _headerLoad;
  int _headersVersion = 0;

  void _invalidateHeaders() {
    _headersVersion++;
    _headersLoaded = false;
    _headerLoad = null;
    _cachedCookies = const {};
    _cachedUserAgent = null;
  }

  /// Forgets everything the current session earned: the token and every page
  /// parsed with it. A new sign-in must not read the previous user's pages.
  void resetSession() {
    _sessionEpoch++;
    _clearToken();
    _csrf = null;
    _invalidateHeaders();
    _cachedProfile = null;
    _cards.clear();
    _resetDnf();
    _foundLogs.clear();
    _foundDates.clear();
    _labDates = null;
  }

  bool _stale(int epoch) => epoch != _sessionEpoch;

  /// Waits for any in-flight cookie merge so teardown's clear is not undone.
  Future<void> waitForCookieWrites() => _client._cookieQueue;

  void close() => _client.close();

  /// The cache card's fetches, kept for the app run; only successes are stored
  /// so a Retry starts a fresh request.
  final _cards = <String, _CardCache>{};

  @override
  CachedCacheCard? cachedCard(String geocode) {
    final code = geocode.trim().toUpperCase();
    final card = _cards[code];
    if (card == null) return null;
    _touchCard(code);
    return CachedCacheCard(
      details: card.details,
      logs: card.logs,
      gallery: card.gallery,
    );
  }

  /// A code list can resolve hundreds of pages; the opened cards kept for the
  /// card stay bounded to the recent ones.
  static const _cardCacheCap = 20;

  void _touchCard(String key) {
    final card = _cards.remove(key);
    if (card != null) _cards[key] = card;
  }

  void _rememberCard(
    String key,
    void Function(_CardCache card) update,
    int epoch,
  ) {
    if (_stale(epoch)) return;
    final card = _cards.remove(key) ?? _CardCache();
    update(card);
    _cards[key] = card;
    while (_cards.length > _cardCacheCap) {
      _cards.remove(_cards.keys.first);
    }
  }

  /// Keeps a card page, newest last, so the cap drops the oldest whole card.
  void _rememberDetails(CacheDetails details, int epoch) {
    _rememberCard(details.geocode.toUpperCase(), (card) {
      if (card.details?.galleryGuid != details.galleryGuid) {
        card.gallery = null;
      }
      card.details = details;
    }, epoch);
  }

  void _rememberLogs(String geocode, List<CacheLog> logs, int epoch) {
    _rememberCard(geocode.toUpperCase(), (card) => card.logs = logs, epoch);
  }

  void _rememberGallery(String geocode, List<CacheImage> photos, int epoch) {
    _rememberCard(
      geocode.toUpperCase(),
      (card) => card.gallery = photos,
      epoch,
    );
  }

  /// The DNF list is built lazily from My Logs and cached per refresh.
  _UserLogsPager? _dnfPager;
  Map<String, String>? _dnfHeaders;
  final _dnfEntries = <_LogEntry>[];
  int _dnfResolved = 0;
  int _dnfGeneration = 0;
  final _dnfKept = <Cache>[];
  final _dnfDates = <String, String>{};
  bool _dnfExhausted = false;

  void _resetDnf() {
    _dnfGeneration++;
    _dnfPager = null;
    _dnfHeaders = null;
    _dnfEntries.clear();
    _dnfResolved = 0;
    _dnfKept.clear();
    _dnfDates.clear();
    _dnfExhausted = false;
  }

  static const _dnfPageCap = 1000;

  /// My Logs pagers for found dates, one per found log type.
  final _foundLogs = <int, _UserLogsPager>{};
  final _foundDates = <String, String>{};

  /// Lab log dates from the Labs site, rebuilt on refresh. Lab finds are not
  /// in My Logs, so they need their own source.
  Map<String, String>? _labDates;

  /// Searches the caches inside a viewport.
  ///
  /// [lat],[lon] are the centre of the viewport and [box] its bounds: a map
  /// search answers with the caches inside that rectangle only, which keeps
  /// both the response and the number of pins on the map small. The answer is
  /// the nearest [take] caches, so [SearchPage.capped] tells whether caches
  /// inside the box were left out.
  Future<SearchPage> searchViewport({
    required double lat,
    required double lon,
    required SearchBox box,
    int take = 500,
    int skip = 0,
  }) => _searchPage(
    _searchUri(lat: lat, lon: lon, box: box, take: take, skip: skip),
    distanceOrigin: (lat: lat, lon: lon),
  );

  /// Searches site caches by keyword around [lat],[lon] in distance order,
  /// paged by [skip] and [take]. Premium only on geocaching.com.
  Future<SearchPage> searchByName({
    required String query,
    required double lat,
    required double lon,
    int take = 50,
    int skip = 0,
  }) => _searchPage(
    _searchUri(
      lat: lat,
      lon: lon,
      cn: query,
      take: take,
      skip: skip,
      sort: 'distance',
      asc: true,
    ),
    allowMissingPremiumCoordinates: true,
  );

  /// The caches this user found, newest first.
  ///
  /// The search result has no user log date, so [includeLogDates] reads the
  /// My Logs found page and attaches the newest matching raw date.
  Future<SearchPage> foundCaches({
    required String username,
    int take = 50,
    int skip = 0,
    bool includeLogDates = false,
  }) async {
    final epoch = _sessionEpoch;
    final page = await _searchPage(
      _searchUri(
        fb: username,
        hf: '0',
        sa: true,
        sort: 'foundDate',
        asc: false,
        take: take,
        skip: skip,
      ),
      allowMissingPremiumCoordinates: true,
    );
    if (_stale(epoch)) throw SessionExpiredException();
    if (!includeLogDates) return page;
    if (skip == 0) {
      _foundLogs.clear();
      _foundDates.clear();
      _labDates = null;
    }
    if (page.caches.isEmpty) return page;

    try {
      await _fillFoundDates(page).timeout(logDateTimeout);
    } on TimeoutException {
      // The list must still load; the abandoned pass keeps only dates.
      if (!_stale(epoch)) _foundLogs.clear();
    }
    if (_stale(epoch)) throw SessionExpiredException();

    final dates = <String, String>{};
    for (final cache in page.caches) {
      final date = _foundDates[cache.geocode];
      if (date != null) dates[cache.geocode] = date;
    }
    return SearchPage(
      caches: page.caches,
      total: page.total,
      logDates: dates,
      capped: page.capped,
    );
  }

  Future<void> _fillFoundDates(SearchPage page) async {
    final epoch = _sessionEpoch;
    final deadline = DateTime.now().add(logDateTimeout);
    // Found it, Attended and Webcam Photo Taken are the log types the site
    // counts as finds. Each has its own My Logs filter.
    const foundLts = [2, 10, 11];
    const pageBudget = 10;
    bool allDated() => page.caches.every(
      (cache) => _isLab(cache) || _foundDates.containsKey(cache.geocode),
    );

    final headers = await _htmlHeaders();
    if (_stale(epoch)) return;
    for (final lt in foundLts) {
      if (_stale(epoch)) return;
      if (allDated() || !DateTime.now().isBefore(deadline)) break;
      try {
        final pager = _foundLogs.putIfAbsent(
          lt,
          () => _UserLogsPager(this, lt: lt),
        );
        var pagesRead = 0;
        while (pager.hasMore &&
            pagesRead < pageBudget &&
            !allDated() &&
            DateTime.now().isBefore(deadline)) {
          await pager.readNext(headers);
          pagesRead++;
          if (_stale(epoch)) return;
          for (final entry in pager.entries) {
            _foundDates.putIfAbsent(entry.geocode, () => entry.date);
          }
        }
      } on SessionExpiredException {
        rethrow;
      } on Object {
        // Dates are additive; a broken My Logs list must not hide the finds.
      }
    }

    // Lab finds are logged as Found it but are not in My Logs. The Labs site
    // has its own list; read it once per refresh and match by code or name.
    final labCaches = page.caches
        .where((cache) => !_foundDates.containsKey(cache.geocode))
        .where(_isLab)
        .toList();
    if (labCaches.isEmpty || !DateTime.now().isBefore(deadline)) return;

    final remaining = deadline.difference(DateTime.now());
    final labDates = _labDates ?? await _readLabDates(remaining);
    if (_stale(epoch)) return;
    _labDates = labDates;
    for (final cache in labCaches) {
      final date =
          labDates['code:${cache.geocode}'] ??
          labDates['name:${_normalizeLabName(cache.name)}'];
      if (date != null) _foundDates[cache.geocode] = date;
    }
  }

  static const _labLogsUrl = 'https://labs.geocaching.com/logs';
  static const _labLoginUrl =
      'https://labs.geocaching.com/LoginGeocaching/GeocachingLogin'
      '?returnUrl=%2Flogs';
  static final _labDate = RegExp(
    r'\d{1,2}/\d{1,2}/\d{4}'
    r'|\d{4}-\d{2}-\d{2}'
    r'|\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{1,2},\s+\d{4}\b'
    r'|\b\d{1,2}\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{4}\b',
    caseSensitive: false,
  );
  static final _labCode = RegExp(
    r'\b(?:AL|GC)[0-9A-Z]{2,}\b',
    caseSensitive: false,
  );

  bool _isLab(Cache cache) => cache.typeId == 1306 || cache.typeId == 1853;

  Future<Map<String, String>> _readLabDates(Duration timeout) async {
    if (timeout <= Duration.zero) return const {};
    final epoch = _sessionEpoch;
    try {
      final headers = await _htmlHeaders();
      if (_stale(epoch)) return const {};
      var response = await _client
          .get(Uri.parse(_labLogsUrl), headers: headers)
          .timeout(timeout);
      if (_stale(epoch)) return const {};
      var document = _labDocument(response);
      if (_isSignInPage(document)) {
        response = await _client
            .get(Uri.parse(_labLoginUrl), headers: headers)
            .timeout(timeout);
        if (_stale(epoch)) return const {};
        document = _labDocument(response);
      }
      if (response.statusCode != 200 || _isSignInPage(document)) {
        return const {};
      }
      return _parseLabDates(document);
    } on Object {
      // Dates are additive; a Labs failure must not hide the finds.
      return const {};
    }
  }

  Document _labDocument(http.Response response) =>
      html_parser.parse(utf8.decode(response.bodyBytes, allowMalformed: true));

  bool _isSignInPage(Document document) =>
      document.querySelector('input[name=UsernameOrEmail]') != null ||
      document.querySelector('#UsernameOrEmail') != null ||
      document.querySelector('form[action*=signin]') != null;

  /// A 200 whose body is the site's sign-in page: the session is dead, not
  /// unreadable. The site answers a cookie-less call with the page, not a 401.
  bool _isSignInBody(String body) =>
      body.trimLeft().startsWith('<') && _isSignInPage(html_parser.parse(body));

  Map<String, String> _parseLabDates(Document document) {
    final dates = <String, String>{};
    final seen = <Element>{};
    final containers = <Element>[
      ...document.querySelectorAll('tr'),
      ...document.querySelectorAll('li, article, .card, .log, .log-item'),
    ];
    for (final container in containers) {
      if (!seen.add(container)) continue;
      final text = container.text;
      final date = _labDate.firstMatch(text)?.group(0);
      if (date == null) continue;
      final code = _labCode.firstMatch(text)?.group(0);
      if (code != null) dates['code:${code.toUpperCase()}'] = date;
      final name = _labName(container);
      if (name.isNotEmpty) dates['name:${_normalizeLabName(name)}'] = date;
    }
    return dates;
  }

  String _labName(Element container) {
    var best = '';
    for (final anchor in container.querySelectorAll('a')) {
      final text = anchor.text.trim();
      if (text.length > best.length) best = text;
    }
    if (best.isNotEmpty) return best;
    for (final selector in ['h1', 'h2', 'h3', 'h4', 'h5', 'h6']) {
      final text = container.querySelector(selector)?.text.trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    final text = container.text.replaceAll(_labDate, ' ').trim();
    return text.split(RegExp(r'\s{2,}|\n')).first.trim();
  }

  String _normalizeLabName(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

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
    allowMissingPremiumCoordinates: true,
  );

  /// The caches this user logged a Did Not Find on and has not found.
  ///
  /// The search API cannot filter by DNF logs, so My Logs is the source of the
  /// codes and dates. Each code is then resolved through the JSON search to
  /// get its current status and position.
  Future<SearchPage> dnfCaches({int take = 50, int skip = 0}) async {
    if (skip == 0) _resetDnf();
    final generation = _dnfGeneration;
    final wanted = (skip + take).clamp(0, _dnfPageCap).toInt();
    await _resolveDnfUntil(wanted, generation);
    if (generation != _dnfGeneration) {
      return const SearchPage(caches: [], total: 0);
    }
    final start = skip.clamp(0, _dnfKept.length).toInt();
    final end = (start + take).clamp(0, _dnfKept.length).toInt();
    final slice = _dnfKept.sublist(start, end);
    final dates = <String, String>{};
    for (final cache in slice) {
      final date = _dnfDates[cache.geocode];
      if (date != null) dates[cache.geocode] = date;
    }
    final total = _dnfExhausted ? _dnfKept.length : _dnfPageCap;
    return SearchPage(caches: slice, total: total, logDates: dates);
  }

  Future<void> _resolveDnfUntil(int wanted, int generation) async {
    while (_dnfKept.length < wanted) {
      if (generation != _dnfGeneration) return;
      if (_dnfResolved < _dnfEntries.length) {
        await _resolveDnfChunk(wanted - _dnfKept.length, generation);
        continue;
      }
      if (_dnfExhausted) return;
      await _readDnfPage(generation);
    }
  }

  Future<void> _readDnfPage(int generation) async {
    var pager = _dnfPager;
    if (pager == null) {
      if (generation != _dnfGeneration) return;
      pager = _dnfPager = _UserLogsPager(this, lt: 3);
    }
    var headers = _dnfHeaders;
    if (headers == null) {
      headers = await _htmlHeaders();
      if (generation != _dnfGeneration) return;
      _dnfHeaders = headers;
    }
    if (!pager.hasMore) {
      _dnfExhausted = true;
      return;
    }
    final before = pager.entries.length;
    await pager.readNext(headers);
    if (generation != _dnfGeneration) return;
    for (var i = before; i < pager.entries.length; i++) {
      final entry = pager.entries[i];
      _dnfEntries.add(entry);
      _dnfDates[entry.geocode] = entry.date;
    }
    if (!pager.hasMore && _dnfResolved >= _dnfEntries.length) {
      _dnfExhausted = true;
    }
  }

  Future<void> _resolveDnfChunk(int maxEntries, int generation) async {
    const workers = 4;
    final count = math.min(
      math.min(workers, maxEntries),
      _dnfEntries.length - _dnfResolved,
    );
    if (count <= 0) return;
    final end = _dnfResolved + count;
    final chunk = _dnfEntries.sublist(_dnfResolved, end);
    final answers = await Future.wait(
      chunk.map((entry) async {
        try {
          return (entry, await lookupCode(entry.geocode));
        } on SessionExpiredException {
          rethrow;
        } on RateLimitedException {
          rethrow;
        } on Object {
          return (entry, Cache.unresolved(entry.geocode, name: entry.name));
        }
      }),
    );
    if (generation != _dnfGeneration) return;
    for (final (_, cache) in answers) {
      if (!cache.userFound) _dnfKept.add(cache);
    }
    _dnfResolved = end;
  }

  Uri _searchUri({
    double? lat,
    double? lon,
    SearchBox? box,
    String? cn,
    String? fb,
    String? hb,
    String? hf,
    bool sa = false,
    int take = 500,
    int skip = 0,
    String? sort = 'distance',
    bool? asc = true,
  }) => Uri.parse('$_base$_searchPath').replace(
    queryParameters: {
      if (lat != null && lon != null) 'origin': '$lat,$lon',
      if (lat != null && lon != null && box == null && sort == 'distance')
        'dorigin': '$lat,$lon',
      if (box != null) 'box': box.queryValue,
      if (box != null) 'rad': _rad,
      'cn': ?cn,
      'fb': ?fb,
      'hb': ?hb,
      'hf': ?hf,
      if (sa) 'sa': '1',
      'take': '$take',
      'skip': '$skip',
      'sort': ?sort,
      if (asc != null) 'asc': '$asc',
      'app': 'kitko',
    },
  );

  Future<SearchPage> _searchPage(
    Uri uri, {
    ({double lat, double lon})? distanceOrigin,
    bool allowMissingPremiumCoordinates = false,
  }) async {
    final epoch = _sessionEpoch;
    var response = await _search(uri);
    if (_stale(epoch)) throw SessionExpiredException();
    // A cached token can go stale while the website session is still fine:
    // refresh it once and retry before giving up.
    if (_authFailed(response.statusCode)) {
      _clearToken();
      response = await _search(uri);
      if (_stale(epoch)) throw SessionExpiredException();
      if (_authFailed(response.statusCode)) {
        _clearToken();
        throw SessionExpiredException();
      }
    }
    _checkStatus(response);
    if (_isSignInBody(response.body)) throw SessionExpiredException();
    return _parsePage(
      response.body,
      distanceOrigin: distanceOrigin,
      allowMissingPremiumCoordinates: allowMissingPremiumCoordinates,
    );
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
  Future<Map<String, String>> _headers() async {
    while (!_headersLoaded) {
      final load = _headerLoad ??= _loadHeaders();
      try {
        await load;
      } finally {
        if (identical(_headerLoad, load)) _headerLoad = null;
      }
    }
    return _headersFor(_cachedCookies, _cachedUserAgent);
  }

  Future<void> _loadHeaders() async {
    final version = _headersVersion;
    final epoch = _sessionEpoch;
    final cookies = await _session.cookies();
    final userAgent = await _session.userAgent();
    if (_stale(epoch) || version != _headersVersion) return;
    _cachedCookies = cookies;
    _cachedUserAgent = userAgent;
    _headersLoaded = true;
  }

  /// The header set for the legacy HTML pages: the site treats them as normal
  /// page loads, not XHR calls.
  Future<Map<String, String>> _htmlHeaders() async {
    final headers = await _headers();
    headers.remove('X-Requested-With');
    return headers;
  }

  /// The same header set for a *candidate* session: the cookies the login
  /// WebView holds right now, not the ones already stored.
  Map<String, String> _headersFor(
    Map<String, String> cookies,
    String? userAgent,
  ) {
    final headers = <String, String>{
      'User-Agent': '${userAgent ?? _fallbackUserAgent} $clientUserAgent',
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
      response = await _rawClient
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
  @override
  Future<UserProfile> profile() async {
    final epoch = _sessionEpoch;
    final cached = _cachedProfile;
    if (cached != null) return cached;
    final response = await _client
        .get(
          Uri.parse('$_base/play/serverparameters/params'),
          headers: await _headers(),
        )
        .timeout(_timeout);
    if (_stale(epoch)) throw SessionExpiredException();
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
    final reference = user['referenceCode'];
    final dateFormat = user['dateFormat'];
    return _cachedProfile = UserProfile(
      username: username,
      avatarUrl: _normalizeAvatar(avatar is String ? avatar : null),
      referenceCode: reference is String && reference.isNotEmpty
          ? reference
          : null,
      isPremium: _isPremium(user['userType']),
      dateFormat: dateFormat is String && dateFormat.isNotEmpty
          ? dateFormat
          : null,
    );
  }

  static bool _isPremium(Object? userType) {
    if (userType is! String) return false;
    final lower = userType.toLowerCase();
    return lower.contains('premium') || lower.contains('charter');
  }

  /// The header set for a write: the normal website headers plus the bearer
  /// token the reference attaches to every website call, not only to search.
  Future<Map<String, String>> _writeHeaders() async {
    final headers = await _headers();
    final token = await _authorization(headers);
    return {...headers, 'Authorization': token};
  }

  /// A page fetch that uses the bearer token, refreshing it once if the site
  /// rejects a cached token while the cookie session is still live.
  Future<http.Response> _writeGet(Uri uri) async {
    final epoch = _sessionEpoch;
    var response = await _client
        .get(uri, headers: await _writeHeaders())
        .timeout(_timeout);
    if (_stale(epoch)) throw SessionExpiredException();
    if (_authFailed(response.statusCode)) {
      _clearToken();
      response = await _client
          .get(uri, headers: await _writeHeaders())
          .timeout(_timeout);
      if (_stale(epoch)) throw SessionExpiredException();
      if (_authFailed(response.statusCode)) _clearToken();
    }
    _checkStatus(response);
    return response;
  }

  @override
  Future<LogFormInfo> loadLogForm(String geocode, {String? logCode}) async {
    final path = logCode == null
        ? '/live/geocache/$geocode/log'
        : '/live/geocache/$geocode/log/$logCode/edit';
    final response = await _writeGet(Uri.parse('$_base$path'));
    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (_isSignInPage(html_parser.parse(html))) throw SessionExpiredException();
    // A browser page can change shape. The write does not need it: a normal
    // cache offers these four types.
    return parseLogFormInfo(html) ?? const LogFormInfo(logTypes: [2, 3, 4, 45]);
  }

  @override
  Future<int?> loadFavoritePoints(String referenceCode) async {
    final response = await _writeGet(
      Uri.parse(
        '$_base/api/proxy/web/v1/users/$referenceCode/availablefavoritepoints',
      ),
    );
    return int.tryParse(response.body.trim());
  }

  @override
  Future<List<InventoryTrackable>> loadTrackableInventory() async {
    final response = await _writeGet(
      Uri.parse(
        '$_base/api/proxy/trackables'
        '?inCollection=false&inInventory=true&take=1000&skip=0',
      ),
    );
    final decoded = _decodeJsonOrNull(response.body);
    if (decoded is! List) throw SearchFailedException(-1);
    return [
      for (final entry in decoded)
        if (entry is Map &&
            entry['referenceCode'] is String &&
            entry['name'] is String)
          InventoryTrackable(
            referenceCode: entry['referenceCode'] as String,
            name: entry['name'] as String,
          ),
    ];
  }

  @override
  Future<String> createLog(LogDraft draft) async {
    final response = await _writeWithFreshCsrf((csrf) => _postLog(draft, csrf));
    return _writtenLogReference(response);
  }

  /// One CSRF refresh and resend, as the site's stale-token answer needs.
  Future<http.Response> _writeWithFreshCsrf(
    Future<http.Response> Function(String csrf) send, {
    bool refreshFirst = true,
  }) async {
    final epoch = _sessionEpoch;
    Future<http.Response> attempt({required bool refresh}) async {
      final csrf = await _csrfToken(refresh: refresh);
      return send(csrf);
    }

    try {
      final response = await attempt(refresh: refreshFirst);
      if (_stale(epoch)) throw SessionExpiredException();
      if (response.statusCode != 403) return response;
    } on SessionExpiredException {
      if (_stale(epoch)) rethrow;
      // A stale bearer token can make the CSRF fetch answer 403.
    }
    // A 403 can mean a stale CSRF token or a stale bearer token. Refresh both.
    _clearToken();
    _csrf = null;
    final response = await attempt(refresh: true);
    if (_stale(epoch)) throw SessionExpiredException();
    return response;
  }

  void _clearToken() {
    _token = null;
    _tokenExpiry = null;
  }

  /// A 2xx is done, a 2xx sign-in page is a dead session, anything else fails.
  void _checkWrite(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwWriteFailure(response);
    }
    if (_isSignInBody(response.body)) throw SessionExpiredException();
  }

  /// A 2xx tRPC answer can carry `[0].error`, so check its message too.
  void _checkTrpcError(Object? body, int statusCode) {
    final message = _trpcMessage(body);
    if (message != null) {
      throw LogPostException(message, statusCode: statusCode);
    }
  }

  /// Reads a log write's reply, or throws the site's answer.
  String _writtenLogReference(http.Response response) {
    _checkWrite(response);
    final body = _decodeJsonOrNull(response.body);
    _checkTrpcError(body, response.statusCode);
    final reference = _logReference(body);
    if (reference == null) throw SearchFailedException(-1);
    return reference;
  }

  Never _throwWriteFailure(http.Response response) {
    if (_authFailed(response.statusCode)) throw SessionExpiredException();
    if (response.statusCode == 429) {
      throw RateLimitedException(_retryAfter(response));
    }
    final message = _trpcMessage(_decodeJsonOrNull(response.body));
    if (message != null) {
      throw LogPostException(message, statusCode: response.statusCode);
    }
    throw SearchFailedException(response.statusCode);
  }

  @override
  Future<List<CacheLog>> fetchMyLogs(CacheDetails details, {int logPage = 1}) =>
      _fetchLogbook(details, logPage: logPage, includeSp: true);

  Future<List<CacheLog>> _fetchLogbook(
    CacheDetails details, {
    required int logPage,
    bool includeSp = false,
  }) async {
    final token = details.userToken;
    if (token == null || token.isEmpty) {
      throw CacheDetailsException(
        'Could not read the logs of ${details.geocode}',
      );
    }
    final response = await _client
        .get(
          Uri.parse('$_base/seek/geocache.logbook').replace(
            queryParameters: {
              'tkn': token,
              'idx': '$logPage',
              'num': '25',
              'decrypt': 'false',
              if (includeSp) 'sp': 'true',
            },
          ),
          headers: await _headers(),
        )
        .timeout(_timeout);
    _checkStatus(response);
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (_isSignInBody(body)) throw SessionExpiredException();
    return parseCacheLogs(body);
  }

  @override
  Future<void> updateLog(String code, LogDraft draft) async {
    final response = await _writeWithFreshCsrf(
      (csrf) => _updateLog(code, draft, csrf),
    );
    _writtenLogReference(response);
  }

  Future<http.Response> _updateLog(String code, LogDraft draft, String csrf) {
    final body = {
      '0': {
        'referenceCode': code,
        'body': {
          'images': draft.imageGuids,
          'logDate': _logDate(draft.date),
          'logText': draft.markdown,
          'logType': draft.typeId,
          'trackables': <Object>[],
          'geocacheReferenceCode': '',
          if (draft.includeFavorite) 'usedFavoritePoint': draft.favorite,
        },
      },
    };
    return _postJson(
      Uri.parse('$_base/api/live/v1/trpc/web.logs.updateGeocacheLog?batch=1'),
      body,
      csrf,
    );
  }

  @override
  Future<void> deleteLog(String code) async {
    final response = await _writeWithFreshCsrf(
      (csrf) => _deleteLog(code, csrf),
    );
    _checkWrite(response);
    _checkTrpcError(_decodeJsonOrNull(response.body), response.statusCode);
  }

  Future<http.Response> _deleteLog(String code, String csrf) {
    final body = {
      '0': {'referenceCode': code, 'reasonText': 'Log was deleted using kitko'},
    };
    return _postJson(
      Uri.parse('$_base/api/live/v1/trpc/web.logs.deleteGeocacheLog?batch=1'),
      body,
      csrf,
    );
  }

  Future<http.Response> _postLog(LogDraft draft, String csrf) {
    final body = {
      '0': {
        'referenceCode': draft.geocode,
        'body': {
          'images': <String>[],
          'logDate': _logDate(draft.date),
          'logText': draft.markdown,
          'logType': draft.typeId,
          'trackables': [
            for (final trackable in draft.trackables)
              if (trackable.kind != TrackableActionKind.none)
                {
                  'trackableCode': trackable.referenceCode,
                  'trackableLogTypeId':
                      trackable.kind == TrackableActionKind.visit ? 75 : 14,
                },
          ],
          'geocacheReferenceCode': '',
          if (draft.includeFavorite) 'usedFavoritePoint': draft.favorite,
        },
      },
    };
    return _postJson(
      Uri.parse('$_base/api/live/v1/trpc/web.logs.createGeocacheLog?batch=1'),
      body,
      csrf,
    );
  }

  Future<http.Response> _postJson(Uri uri, Object body, String csrf) async {
    return _client
        .post(
          uri,
          headers: {
            ...await _writeHeaders(),
            'Content-Type': 'application/json',
            'Accept': _jsonAccept,
            'CSRF-Token': csrf,
          },
          body: jsonEncode(body),
        )
        .timeout(_timeout);
  }

  String? _csrf;

  Future<String> _csrfToken({bool refresh = false}) async {
    final epoch = _sessionEpoch;
    final cached = _csrf;
    if (!refresh && cached != null) return cached;
    final response = await _client
        .get(Uri.parse('$_base/api/auth/csrf'), headers: await _writeHeaders())
        .timeout(_timeout);
    if (_stale(epoch)) throw SessionExpiredException();
    _checkStatus(response);
    if (_isSignInBody(response.body)) throw SessionExpiredException();
    final decoded = _decodeJsonOrNull(response.body);
    final token = decoded is Map ? decoded['csrfToken'] : null;
    if (token is! String || token.isEmpty) throw SearchFailedException(-1);
    _csrf = token;
    return token;
  }

  @override
  Future<String> uploadLogPhoto(
    String logReferenceCode,
    Uint8List bytes,
  ) async {
    Future<http.Response> send(String csrf) async {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$_base/api/live/v1/logs/$logReferenceCode/images'),
      );
      request.headers.addAll({
        ...await _writeHeaders(),
        'Accept': _jsonAccept,
        'CSRF-Token': csrf,
      });
      request.files.add(
        http.MultipartFile.fromBytes(
          'image',
          bytes,
          filename: 'log.jpg',
          contentType: MediaType('image', 'jpeg'),
        ),
      );
      final streamed = await _client.send(request).timeout(_photoTimeout);
      return http.Response.fromStream(streamed).timeout(_photoTimeout);
    }

    final response = await _writeWithFreshCsrf(send);
    _checkWrite(response);
    final decoded = _decodeJsonOrNull(response.body);
    final guid = decoded is Map ? decoded['guid'] : null;
    final url = decoded is Map ? decoded['url'] : null;
    if (guid is! String || guid.isEmpty || url is! String) {
      throw const LogPostException('The photo did not upload.');
    }
    return guid;
  }

  @override
  Future<void> describeLogPhoto(
    String logReferenceCode,
    String guid, {
    required String name,
    required String description,
  }) async {
    if (name.isEmpty && description.isEmpty) return;
    final uri = Uri.parse(
      '$_base/api/live/v1/images/$logReferenceCode/$guid/replace',
    );
    Future<http.Response> send(String csrf) async {
      final request = http.MultipartRequest('PUT', uri);
      request.headers.addAll({
        ...await _writeHeaders(),
        'Accept': _jsonAccept,
        'CSRF-Token': csrf,
      });
      if (name.isNotEmpty) request.fields['name'] = name;
      if (description.isNotEmpty) request.fields['description'] = description;
      final streamed = await _client.send(request).timeout(_photoTimeout);
      return http.Response.fromStream(streamed).timeout(_photoTimeout);
    }

    final response = await _writeWithFreshCsrf(send, refreshFirst: false);
    _checkWrite(response);
    final decoded = _decodeJsonOrNull(response.body);
    final url = decoded is Map ? decoded['url'] : null;
    if (url is! String) {
      throw const LogPostException('The photo details did not save.');
    }
  }

  @override
  Future<void> deleteLogPhoto(String logReferenceCode, String guid) async {
    final response = await _writeWithFreshCsrf(
      (csrf) => _deleteLogPhoto(logReferenceCode, guid, csrf),
    );
    _checkWrite(response);
    _checkTrpcError(_decodeJsonOrNull(response.body), response.statusCode);
  }

  Future<http.Response> _deleteLogPhoto(
    String logReferenceCode,
    String guid,
    String csrf,
  ) {
    final body = {
      '0': {'refCode': logReferenceCode, 'guid': guid},
    };
    return _postJson(
      Uri.parse('$_base/api/live/v1/trpc/web.images.delete?batch=1'),
      body,
      csrf,
    );
  }

  static Object? _decodeJsonOrNull(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  static String? _logReference(Object? body) {
    if (body is! List || body.isEmpty) return null;
    final first = body.first;
    if (first is! Map) return null;
    final result = first['result'];
    if (result is! Map) return null;
    final data = result['data'];
    if (data is! Map) return null;
    final code = data['logReferenceCode'];
    return code is String && code.isNotEmpty ? code : null;
  }

  static String? _trpcMessage(Object? body) {
    if (body is! List || body.isEmpty) return null;
    final first = body.first;
    if (first is! Map) return null;
    final error = first['error'];
    if (error is! Map) return null;
    final json = error['json'];
    final raw = json is Map ? json['message'] : error['message'];
    return raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
  }

  static String _logDate(DateTime date) {
    final local = date.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}'
        'T${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  /// Resolves a GC code to a cache from its cache page.
  ///
  /// The JSON search is a keyword search, so it is not tried: the cache page
  /// is the only place that resolves a code exactly.
  Future<Cache> lookupCode(String code) async {
    final normalized = code.trim().toUpperCase();
    if (!isGcCode(normalized)) {
      throw CacheLookupException('"$code" is not a GC code');
    }
    return _lookupCodePage(normalized);
  }

  Future<Cache> _lookupCodePage(String code) async {
    final epoch = _sessionEpoch;
    final response = await _client
        .get(
          Uri.parse('$_base/geocache/$code')
              .replace(queryParameters: {'decrypt': 'y'}),
          headers: await _headers(),
        )
        .timeout(_timeout);
    if (_stale(epoch)) throw SessionExpiredException();
    if (response.statusCode == 404) {
      throw CacheLookupException('No cache with code $code');
    }
    _checkStatus(response);

    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    final document = html_parser.parse(html);
    if (_isSignInPage(document)) throw SessionExpiredException();
    final name =
        document.querySelector('#ctl00_ContentBody_CacheName')?.text.trim() ??
        document.querySelector('h1.heading-3')?.text.trim();
    // Live pages write the icon as xlink:href, which package:html keys by
    // AttributeName; read the values instead of a string key.
    final typeHrefs = <String?>[
      for (final use in document.querySelectorAll('use'))
        ...use.attributes.values,
    ];
    final typeId = _typeIdFromIcon(typeHrefs);
    final typeName = Cache.types[typeId]?.name ?? 'Cache';
    final pageCode =
        document.querySelector('.CoordInfoCode')?.text.trim() ??
        document.querySelector('.span__gccode')?.text.trim();
    final geocode = pageCode == null || pageCode.isEmpty ? code : pageCode;

    // A basic account gets the lock page: the site still states the cache's
    // name, code and type, and withholds the coordinates and details.
    if (document.querySelector('.lock-icon') != null) {
      return Cache(
        geocode: geocode,
        name: name == null || name.isEmpty ? geocode : name,
        typeId: typeId,
        typeName: typeName,
        lat: 0,
        lon: 0,
        hasCoordinates: false,
        premiumOnly: true,
      );
    }

    final coordinates = document.querySelector('#uxLatLon')?.text.trim();
    if (name == null ||
        name.isEmpty ||
        coordinates == null ||
        coordinates.isEmpty) {
      throw CacheLookupException('Could not read cache $code');
    }
    // The site warns on the page of any cache only Premium members may open.
    final premiumOnly =
        document.querySelector('p.Warning.NoBottomSpacing') != null;
    final ({double lat, double lon}) point;
    try {
      point = parseGcCoordinate(coordinates);
    } on FormatException {
      throw CacheLookupException('Could not read the coordinates of $code');
    }
    final logType = _ownLogType(document);
    final cache = Cache(
      geocode: geocode,
      name: name,
      typeId: typeId,
      typeName: typeName,
      lat: point.lat,
      lon: point.lon,
      userFound: logType == 2 || logType == 10 || logType == 11,
      userDidNotFind: logType == 3,
      premiumOnly: premiumOnly,
    );
    // The card would fetch this same page again: keep what it needs now.
    try {
      _rememberDetails(
        parseCacheDetailsDocument(document, html, geocode: cache.geocode),
        epoch,
      );
    } on FormatException {
      // No card details on this page; the pin is still usable.
    }
    return cache;
  }

  /// The cache page's facts, description and attachments.
  ///
  /// A locked page is a [CacheDetailsException] so the card can say why the
  /// description is missing; a stale session is a [SessionExpiredException],
  /// like every other call.
  @override
  Future<CacheDetails> loadCacheDetails(
    String geocode, {
    bool refresh = false,
  }) async {
    final epoch = _sessionEpoch;
    final code = geocode.trim().toUpperCase();
    if (!refresh) {
      final cached = _cards[code]?.details;
      if (cached != null) {
        _touchCard(code);
        return cached;
      }
    }
    final response = await _client
        .get(
          Uri.parse('$_base/geocache/$code')
              .replace(queryParameters: {'decrypt': 'y'}),
          headers: await _headers(),
        )
        .timeout(_timeout);
    if (_stale(epoch)) throw SessionExpiredException();
    if (response.statusCode == 404) {
      _cards.remove(code);
      throw CacheGoneException(code);
    }
    _checkStatus(response);

    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (_isSignInBody(html)) throw SessionExpiredException();
    final CacheDetails details;
    try {
      details = parseCacheDetails(html, geocode: code);
    } on PremiumOnlyException {
      _cards.remove(code);
      rethrow;
    } on FormatException {
      throw CacheDetailsException('Could not read cache $code');
    }
    _rememberDetails(details, epoch);
    return details;
  }

  /// A page of [page]'s logbook, 25 logs; the site pages by index, not by row.
  @override
  Future<List<CacheLog>> loadLogs(
    CacheDetails page, {
    bool refresh = false,
    int logPage = 1,
  }) async {
    final epoch = _sessionEpoch;
    final code = page.geocode.toUpperCase();
    if (logPage == 1 && !refresh) {
      final cached = _cards[code]?.logs;
      if (cached != null) {
        _touchCard(code);
        return cached;
      }
    }
    final logs = await _fetchLogbook(page, logPage: logPage);
    if (_stale(epoch)) throw SessionExpiredException();
    if (logPage == 1) _rememberLogs(code, logs, epoch);
    return logs;
  }

  /// The photos of [page]'s gallery, empty when the cache has no gallery.
  @override
  Future<List<CacheImage>> loadGallery(
    CacheDetails page, {
    bool refresh = false,
  }) async {
    final epoch = _sessionEpoch;
    final code = page.geocode.toUpperCase();
    if (!refresh) {
      final cached = _cards[code]?.gallery;
      if (cached != null) {
        _touchCard(code);
        return cached;
      }
    }
    final guid = page.galleryGuid;
    if (guid == null || guid.isEmpty) return const [];
    final response = await _client
        .get(
          Uri.parse('$_base/seek/gallery.aspx')
              .replace(queryParameters: {'guid': guid}),
          headers: await _headers(),
        )
        .timeout(_timeout);
    if (_stale(epoch)) throw SessionExpiredException();
    _checkStatus(response);
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (_isSignInBody(body)) throw SessionExpiredException();

    final photos = parseGallery(body);
    _rememberGallery(code, photos, epoch);
    return photos;
  }

  /// The user's own log type on the cache page, or null when they have none.
  static int? _ownLogType(Document document) {
    final src = document
        .querySelector('#ctl00_ContentBody_GeoNav_logTypeImage')
        ?.attributes['src'];
    final match = RegExp(r'logtypes/48/(\d+)\.png').firstMatch(src ?? '');
    return int.tryParse(match?.group(1) ?? '');
  }

  /// Resolves a TB code from its trackable page.
  Future<Trackable> lookupTrackable(String code) async {
    final normalized = code.trim().toUpperCase();
    if (!isTrackableCode(normalized)) {
      throw TrackableLookupException('"$code" is not a trackable code');
    }
    final response = await _client
        .get(
          Uri.parse('$_base/track/details.aspx')
              .replace(queryParameters: {'tracker': normalized}),
          headers: await _htmlHeaders(),
        )
        .timeout(_timeout);
    if (response.statusCode == 404) {
      throw TrackableLookupException('No trackable with code $normalized');
    }
    _checkStatus(response);

    final document = html_parser.parse(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (_isSignInPage(document)) throw SessionExpiredException();
    if (document.querySelector('#ctl00_ContentBody_ErrorMessageLabel') !=
        null) {
      throw TrackableLookupException('No trackable with code $normalized');
    }
    String? clean(String? value) {
      final trimmed = value?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    }

    String? text(String selector) =>
        clean(document.querySelector(selector)?.text);

    final name = text('#ctl00_ContentBody_lbHeading');
    if (name == null) {
      throw TrackableLookupException('Could not read trackable $normalized');
    }
    final location = document.querySelector(
      '#ctl00_ContentBody_BugDetails_BugLocation',
    );
    final type = document.querySelector('#ctl00_ContentBody_BugTypeImage');
    return Trackable(
      code: text('.CoordInfoCode') ?? normalized,
      name: name,
      typeName: clean(type?.attributes['alt']),
      owner: text('#ctl00_ContentBody_BugDetails_BugOwner'),
      lastSeen:
          clean(location?.attributes['data-name']) ?? clean(location?.text),
    );
  }

  static String? _normalizeAvatar(String? url) {
    if (url == null || url.isEmpty) return null;
    final large = url.replaceFirst('/avatar/', '/user/large/');
    if (large.startsWith('//')) return 'https:$large';
    if (large.startsWith('/')) return '$_base$large';
    return large;
  }

  static final _typeIcon = RegExp(r'cache-types\.svg#icon-([0-9]+)');

  static int? _typeIdFromIcon(Iterable<String?> hrefs) {
    for (final href in hrefs) {
      if (href == null) continue;
      final match = _typeIcon.firstMatch(href);
      if (match == null) continue;
      final id = int.tryParse(match.group(1)!);
      if (id != null && Cache.types.containsKey(id)) return id;
    }
    return null;
  }

  /// Whether the body is a token.
  ///
  /// A 200 is not proof on its own: an anonymous call is redirected to the
  /// sign-in page and comes back as 200 with HTML.
  static bool _isToken(String body) {
    final decoded = _decodeJsonOrNull(body);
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
    final epoch = _sessionEpoch;
    final cached = _token;
    final expiry = _tokenExpiry;
    if (cached != null && (expiry == null || now().isBefore(expiry))) {
      return cached;
    }
    _clearToken();
    final response = await _client
        .get(Uri.parse('$_base$_tokenPath'), headers: headers)
        .timeout(_timeout);
    if (_stale(epoch)) throw SessionExpiredException();
    if (response.statusCode != 200) {
      if (response.statusCode == 429) {
        throw RateLimitedException(_retryAfter(response));
      }
      _clearToken();
      // 401/403 = the session is dead; anything else is a server hiccup the
      // map can show, not a reason to log the user out.
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw SessionExpiredException();
      }
      throw SearchFailedException(response.statusCode);
    }
    if (_isSignInBody(response.body)) {
      _clearToken();
      throw SessionExpiredException();
    }
    final json = _decodeJsonOrNull(response.body);
    if (json is! Map<String, dynamic>) {
      throw SearchFailedException(-1);
    }
    final tokenType = json['token_type'];
    final accessToken = json['access_token'];
    if (tokenType is! String || accessToken is! String) {
      throw SearchFailedException(-1);
    }
    final expiresIn = json['expires_in'];
    if (expiresIn is num && expiresIn.isFinite) {
      // Refresh before the site's lifetime ends, with headroom for clock drift.
      final safeLife = Duration(
        milliseconds: (expiresIn * 800).clamp(0, double.infinity).round(),
      );
      _tokenExpiry = now().add(safeLife);
    } else {
      _tokenExpiry = null;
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
  /// malformed coordinates, and repeated codes. A Premium row without
  /// coordinates is kept on a viewport search and gets an estimated distance
  /// from its order in the site's distance-sorted answer.
  SearchPage _parsePage(
    String body, {
    ({double lat, double lon})? distanceOrigin,
    bool allowMissingPremiumCoordinates = false,
  }) {
    final json = _decodeJsonOrNull(body);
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
        final cache = Cache.fromJson(
          entry,
          allowMissingPremiumCoordinates:
              distanceOrigin != null || allowMissingPremiumCoordinates,
        );
        // Duplicate geocodes would give the map duplicate widget keys.
        if (!seen.add(cache.geocode)) continue;
        caches.add(cache);
      } on FormatException {
        continue;
      }
    }
    if (distanceOrigin != null) {
      _estimateMissingDistances(caches, distanceOrigin);
    }
    final rawTotal = json['total'];
    final total = rawTotal is num && rawTotal.isFinite
        ? rawTotal.toInt()
        : caches.length;
    return SearchPage(
      caches: caches,
      total: total,
      capped: total > results.length,
    );
  }

  /// Fills distances for Premium rows whose coordinates the site withheld.
  ///
  /// This is the order-based heuristic. A row between two located rows gets the
  /// rounded middle of their distances. Rows after the last located row get
  /// one kilometre more. With no located rows at all, they get one kilometre.
  void _estimateMissingDistances(
    List<Cache> caches,
    ({double lat, double lon}) origin,
  ) {
    var lastDistance = 0.0;
    final missing = <int>[];
    for (var i = 0; i < caches.length; i++) {
      final cache = caches[i];
      if (cache.hasCoordinates) {
        final distance = Geolocator.distanceBetween(
          origin.lat,
          origin.lon,
          cache.lat,
          cache.lon,
        );
        for (final index in missing) {
          caches[index] = caches[index].copyWith(
            estimatedDistanceMeters: _smartRoundedAverageDistance(
              distance,
              lastDistance,
            ),
          );
        }
        missing.clear();
        lastDistance = distance;
      } else {
        missing.add(i);
      }
    }
    for (final index in missing) {
      caches[index] = caches[index].copyWith(
        estimatedDistanceMeters: lastDistance == 0 ? 1000 : lastDistance + 1000,
      );
    }
  }

  double _smartRoundedAverageDistance(double newDistance, double lastDistance) {
    final originalDelta = newDistance - lastDistance;
    if (originalDelta <= 0) return (newDistance + lastDistance) / 2;
    var delta = originalDelta;
    while (delta >= 10) {
      delta /= 10;
    }
    final roundingFactor = originalDelta / delta;
    final average = (newDistance + lastDistance) / 2;
    return (average / roundingFactor).round() * roundingFactor;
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

class _LogEntry {
  const _LogEntry(this.geocode, this.name, this.date);

  final String geocode;
  final String name;
  final String date;
}

/// Reads one My Logs list, following the ASP.NET pager one page at a time.
class _UserLogsPager {
  _UserLogsPager(this._client, {required this.lt});

  static const _maxPages = 100;
  static final _gcCode = RegExp(r'GC[0-9A-HJKMNP-TV-Z]{1,5}');
  static final _postback = RegExp(r"__doPostBack\('([^']+)'");
  static final _date = RegExp(r'\d{1,2}/\d{1,2}/\d{4}|\d{4}-\d{2}-\d{2}');

  final GeocachingClient _client;
  final int lt;

  final entries = <_LogEntry>[];
  final _seen = <String>{};
  final _form = <String, String>{};

  Uri? _uri;
  String? _eventTarget;
  bool _started = false;
  bool _finished = false;
  int _pages = 0;

  bool get hasMore => !_finished;

  Future<void> readNext(Map<String, String> headers) async {
    if (_finished) return;
    if (!_started) {
      final uri = Uri.parse('${GeocachingClient._base}/my/logs.aspx')
          .replace(queryParameters: {'s': '1', 'lt': '$lt'});
      final response = await _client._client
          .get(uri, headers: headers)
          .timeout(GeocachingClient._timeout);
      _uri = uri;
      _started = true;
      _consume(response);
      return;
    }

    final target = _eventTarget;
    if (target == null) {
      _finished = true;
      return;
    }
    final body = {..._form, '__EVENTTARGET': target, '__EVENTARGUMENT': ''};
    final response = await _client._client
        .post(
          _uri!,
          headers: {
            ...headers,
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: body,
        )
        .timeout(GeocachingClient._timeout);
    _consume(response);
  }

  void _consume(http.Response response) {
    _client._checkStatus(response);
    final document = html_parser.parse(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (_client._isSignInPage(document)) throw SessionExpiredException();

    final form = document.querySelector('#aspnetForm');
    if (form != null) {
      _form.clear();
      for (final input in form.querySelectorAll('input[type=hidden]')) {
        final name = input.attributes['name'];
        if (name == null || name.isEmpty) continue;
        _form[name] = input.attributes['value'] ?? '';
      }
    }

    var rows = document.querySelectorAll('table.Table tbody tr');
    if (rows.isEmpty) rows = document.querySelectorAll('table tbody tr');
    if (form == null && rows.isEmpty) throw SearchFailedException(-1);
    final before = entries.length;
    for (final row in rows) {
      final entry = _entry(row);
      if (entry == null) continue;
      if (!_seen.add(entry.geocode)) continue;
      entries.add(entry);
    }

    _eventTarget = _nextTarget(document);
    _pages++;
    if (_eventTarget == null ||
        _pages >= _maxPages ||
        entries.length == before) {
      _finished = true;
    }
  }

  _LogEntry? _entry(Element row) {
    final link = row.querySelector('a[href*="/geocache/"]');
    if (link == null) return null;
    final href = link.attributes['href'] ?? '';
    final match = _gcCode.firstMatch(href.toUpperCase());
    if (match == null) return null;
    final geocode = match.group(0)!;

    var name = '';
    for (final anchor in row.querySelectorAll('a[href*="/geocache/"]')) {
      final text = anchor.text.trim();
      if (text.isEmpty || isGcCode(text)) continue;
      name = text;
      break;
    }
    if (name.isEmpty) name = geocode;

    final cells = row.querySelectorAll('td');
    var date = '';
    if (cells.length > 2) date = cells[2].text.trim();
    if (date.isEmpty) {
      for (final cell in cells) {
        final found = _date.firstMatch(cell.text);
        if (found != null) {
          date = found.group(0)!;
          break;
        }
      }
    }
    return _LogEntry(geocode, name, date);
  }

  String? _nextTarget(Document document) {
    for (final link in document.querySelectorAll('a')) {
      final href = link.attributes['href'] ?? '';
      if (!href.contains('__doPostBack')) continue;
      final alt = link.querySelector('img')?.attributes['alt'];
      final label = [
        link.text,
        link.attributes['title'],
        link.attributes['aria-label'],
        alt,
      ].whereType<String>().join(' ').trim().toLowerCase();
      if (!label.contains('next') &&
          label != '>' &&
          label != '›' &&
          label != '»') {
        continue;
      }
      final match = _postback.firstMatch(href);
      if (match != null) return match.group(1);
    }
    return null;
  }
}

/// Merges Set-Cookie replies into the stored session, so cookies the site
/// issues mid-session (like the CSRF cookie) are sent on later requests.
class _CookieSavingClient extends http.BaseClient {
  _CookieSavingClient(
    this._inner,
    this._session,
    this._epoch,
    this._onCookiesSaved,
  );

  final http.Client _inner;
  final SessionStore _session;
  final int Function() _epoch;
  final void Function() _onCookiesSaved;
  Future<void> _cookieQueue = Future<void>.value();

  bool _stale(int epoch) => epoch != _epoch();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final epoch = _epoch();
    final response = await _inner.send(request);
    final headers = response.headersSplitValues['set-cookie'];
    if (headers != null && !_stale(epoch)) {
      await _saveCookies(headers, epoch);
    }
    return response;
  }

  @override
  void close() => _inner.close();

  Future<void> _saveCookies(List<String> headers, int epoch) async {
    final cookies = <String, String?>{};
    for (final header in headers) {
      try {
        final cookie = Cookie.fromSetCookieValue(header);
        final expired =
            cookie.value.isEmpty ||
            (cookie.maxAge != null && cookie.maxAge! <= 0) ||
            (cookie.expires != null &&
                !cookie.expires!.isAfter(DateTime.now()));
        cookies[cookie.name] = expired ? null : cookie.value;
      } on FormatException {
        // Ignore a malformed cookie header and keep the response.
      }
    }
    if (cookies.isEmpty) return;
    final pending = _cookieQueue;
    final next = pending.then((_) => _mergeCookies(cookies, epoch));
    _cookieQueue = next;
    await next;
  }

  Future<void> _mergeCookies(Map<String, String?> cookies, int epoch) async {
    try {
      final current = await _session.cookies();
      if (_stale(epoch)) return;
      final merged = {...current};
      cookies.forEach((name, value) {
        if (value == null || value.isEmpty) {
          merged.remove(name);
        } else {
          merged[name] = value;
        }
      });
      if (_stale(epoch)) return;
      await _session.save(merged);
      if (_stale(epoch)) return;
      _onCookiesSaved();
    } on Exception {
      // A storage failure must not fail a response the site already sent.
    }
  }
}
