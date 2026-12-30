import 'dart:async';

import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_details_loader.dart';

/// A loader the card tests drive directly: counts every call, caches
/// successes like the client does, and throws whatever the test sets.
class FakeDetailsLoader implements CacheDetailsLoader {
  FakeDetailsLoader({this.page, this.logs = const [], this.gallery = const []});

  CacheDetails? page;
  List<CacheLog> logs;
  List<CacheImage> gallery;

  Object? pageError;
  Object? logsError;
  Object? galleryError;

  /// Holds the details fetch open so a test can look at the loading state.
  Completer<void>? pageGate;

  /// Holds a first-page log fetch open.
  Completer<void>? logsGate;

  /// Holds a later log page open, so a test can race Show more with refresh.
  Completer<void>? logMoreGate;

  int pageCalls = 0;
  int logCalls = 0;
  int galleryCalls = 0;

  /// Every geocode the card asked for, in order.
  final geocodes = <String>[];

  CacheDetails? _pageCache;
  List<CacheLog>? _logsCache;
  List<CacheImage>? _galleryCache;

  /// Fills the fake's cache without counting as a load.
  void seedCache({
    CacheDetails? page,
    List<CacheLog>? logs,
    List<CacheImage>? gallery,
  }) {
    _pageCache = page;
    _logsCache = logs;
    _galleryCache = gallery;
  }

  @override
  CachedCacheCard? cachedCard(String geocode) {
    if (_pageCache == null && _logsCache == null && _galleryCache == null) {
      return null;
    }
    return CachedCacheCard(
      details: _pageCache,
      logs: _logsCache,
      gallery: _galleryCache,
    );
  }

  @override
  Future<CacheDetails> loadCacheDetails(
    String geocode, {
    bool refresh = false,
  }) async {
    pageCalls++;
    geocodes.add(geocode);
    if (pageGate != null) await pageGate!.future;
    if (pageError != null) throw pageError!;
    if (!refresh && _pageCache != null) return _pageCache!;
    final value = page ?? CacheDetails(geocode: geocode);
    _pageCache = value;
    return value;
  }

  @override
  Future<List<CacheLog>> loadLogs(
    CacheDetails page, {
    bool refresh = false,
    int logPage = 1,
  }) async {
    logCalls++;
    final gate = logPage > 1 ? logMoreGate : logsGate;
    if (gate != null) await gate.future;
    if (logsError != null) throw logsError!;
    if (logPage > 1) {
      return logs.skip((logPage - 1) * 25).take(25).toList();
    }
    if (!refresh && _logsCache != null) return _logsCache!;
    _logsCache = logs.take(25).toList();
    return _logsCache!;
  }

  @override
  Future<List<CacheImage>> loadGallery(
    CacheDetails page, {
    bool refresh = false,
  }) async {
    galleryCalls++;
    if (galleryError != null) throw galleryError!;
    if (!refresh && _galleryCache != null) return _galleryCache!;
    _galleryCache = gallery;
    return gallery;
  }
}
