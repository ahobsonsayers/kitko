import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_details_loader.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/error_message.dart';
import 'package:kitko/api/geocaching_client.dart' show SessionExpiredException;
import 'package:kitko/log/my_logs_fetch.dart';

/// One cache card open: cached content first, then a background refresh.
class CacheCardController extends ChangeNotifier {
  CacheCardController({
    required this.loader,
    required String geocode,
    required this.onSessionExpired,
  }) : _geocode = geocode.trim().toUpperCase();

  final CacheDetailsLoader loader;
  final String _geocode;
  final VoidCallback onSessionExpired;

  CacheDetails? _page;
  List<CacheLog>? _logs;
  List<CacheImage>? _gallery;
  List<CacheLog> _ownLogs = const [];
  String? _dateFormat;
  bool _loadingPage = false;
  bool _loadingLogs = false;
  bool _loadingMore = false;
  bool _loadingGallery = false;
  bool _locked = false;
  String? _pageError;
  String? _logsError;
  String? _moreError;
  String? _galleryError;
  int _logsPage = 1;
  bool _logsExhausted = false;
  bool _started = false;
  bool _disposed = false;
  int _pageGen = 0;
  int _logsGen = 0;
  int _galleryGen = 0;
  int _ownLogsGen = 0;

  CacheDetails? get page => _page;
  List<CacheLog>? get logs => _logs;
  List<CacheImage>? get gallery => _gallery;
  List<CacheLog> get ownLogs => _ownLogs;
  String? get dateFormat => _dateFormat;
  bool get loadingPage => _loadingPage;
  bool get loadingLogs => _loadingLogs;
  bool get loadingMore => _loadingMore;
  bool get loadingGallery => _loadingGallery;
  bool get locked => _locked;
  String? get pageError => _pageError;
  String? get logsError => _logsError;
  String? get moreError => _moreError;
  String? get galleryError => _galleryError;
  int get logsPage => _logsPage;
  bool get logsExhausted => _logsExhausted;

  CacheLogger? get _logger =>
      loader is CacheLogger ? loader as CacheLogger : null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// A background refresh keeps a cached card usable without sign-in.
  void _reportSessionExpired({required bool background}) {
    if (!(background && _page != null)) onSessionExpired();
  }

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    final cached = loader.cachedCard(_geocode);
    if (cached != null) {
      _page = cached.details;
      _logs = cached.logs;
      _gallery = cached.gallery;
      _notify();
    }
    await _refreshPage(background: true);
  }

  Future<void> refreshPage() => _refreshPage(background: false);

  Future<void> refreshOwnLogs() => _loadOwnLogs();

  Future<void> retryLogs() async {
    final page = _page;
    if (_disposed || page == null) return;
    await _refreshLogs(page, background: false);
  }

  Future<void> retryGallery() async {
    final page = _page;
    if (_disposed || page == null) return;
    await _refreshGallery(page, background: false);
  }

  Future<void> loadMoreLogs() async {
    final page = _page;
    final logs = _logs;
    if (_disposed ||
        page == null ||
        logs == null ||
        _loadingLogs ||
        _loadingMore) {
      return;
    }
    final gen = _logsGen;
    _loadingMore = true;
    _moreError = null;
    _notify();
    try {
      final more = await loader.loadLogs(page, logPage: _logsPage + 1);
      if (_disposed || gen != _logsGen) return;
      _logs = [...logs, ...more];
      _logsPage++;
      _logsExhausted = more.isEmpty;
      _loadingMore = false;
      _notify();
    } on SessionExpiredException {
      if (_disposed || gen != _logsGen) return;
      _loadingMore = false;
      _notify();
      onSessionExpired();
    } on Object catch (error) {
      if (_disposed || gen != _logsGen) return;
      _loadingMore = false;
      _moreError = requestErrorMessage(error);
      _notify();
    }
  }

  Future<void> _refreshPage({required bool background}) async {
    if (_disposed) return;
    final gen = ++_pageGen;
    _loadingPage = true;
    _pageError = null;
    _notify();
    final logger = _logger;
    final dateFormatFuture = logger == null
        ? Future<String?>.value()
        : siteDateFormatOf(logger);
    try {
      final page = await loader.loadCacheDetails(_geocode, refresh: true);
      final format = await dateFormatFuture;
      if (_disposed || gen != _pageGen) return;
      _page = page;
      _dateFormat = format ?? _dateFormat;
      _locked = false;
      _pageError = null;
      _loadingPage = false;
      _notify();
      await Future.wait([
        _refreshLogs(page, background: background),
        _refreshGallery(page, background: background),
        _loadOwnLogs(background: background),
      ]);
    } on PremiumOnlyException {
      if (_disposed || gen != _pageGen) return;
      _clearCard();
      _locked = true;
      _loadingPage = false;
      _pageError = null;
      _notify();
    } on SessionExpiredException {
      if (_disposed || gen != _pageGen) return;
      _loadingPage = false;
      _notify();
      _reportSessionExpired(background: background);
    } on CacheGoneException catch (error) {
      if (_disposed || gen != _pageGen) return;
      _clearCard();
      _locked = false;
      _loadingPage = false;
      _pageError = error.message;
      _notify();
    } on Object catch (error) {
      if (_disposed || gen != _pageGen) return;
      _loadingPage = false;
      if (!(background && _page != null)) {
        _pageError = requestErrorMessage(error);
      }
      _notify();
    }
  }

  Future<void> _refreshLogs(
    CacheDetails page, {
    required bool background,
  }) async {
    if (_disposed) return;
    final gen = ++_logsGen;
    _loadingLogs = true;
    _loadingMore = false;
    _logsError = null;
    _moreError = null;
    _notify();
    try {
      final logs = await loader.loadLogs(page, refresh: true);
      if (_disposed || gen != _logsGen) return;
      _logs = logs;
      _logsPage = 1;
      _logsExhausted = false;
      _loadingLogs = false;
      _loadingMore = false;
      _notify();
    } on SessionExpiredException {
      if (_disposed || gen != _logsGen) return;
      _loadingLogs = false;
      _notify();
      _reportSessionExpired(background: background);
    } on Object catch (error) {
      if (_disposed || gen != _logsGen) return;
      _loadingLogs = false;
      if (!(background && _logs != null)) {
        _logsError = requestErrorMessage(error);
      }
      _notify();
    }
  }

  Future<void> _refreshGallery(
    CacheDetails page, {
    required bool background,
  }) async {
    if (_disposed) return;
    final guid = page.galleryGuid;
    if (guid == null || guid.isEmpty) {
      _galleryGen++;
      _gallery = const [];
      _galleryError = null;
      _loadingGallery = false;
      _notify();
      return;
    }
    final gen = ++_galleryGen;
    _loadingGallery = true;
    _galleryError = null;
    _notify();
    try {
      final photos = await loader.loadGallery(page, refresh: true);
      if (_disposed || gen != _galleryGen) return;
      _gallery = photos;
      _loadingGallery = false;
      _notify();
    } on SessionExpiredException {
      if (_disposed || gen != _galleryGen) return;
      _loadingGallery = false;
      _notify();
      _reportSessionExpired(background: background);
    } on Object catch (error) {
      if (_disposed || gen != _galleryGen) return;
      _loadingGallery = false;
      if (!(background && _gallery != null)) {
        _galleryError = requestErrorMessage(error);
      }
      _notify();
    }
  }

  Future<void> _loadOwnLogs({bool background = false}) async {
    final logger = _logger;
    final page = _page;
    if (_disposed || logger == null || page == null) return;
    final gen = ++_ownLogsGen;
    try {
      final logs = await allMyLogs(logger, page);
      if (_disposed || gen != _ownLogsGen) return;
      _ownLogs = logs;
      _notify();
    } on SessionExpiredException {
      if (_disposed || gen != _ownLogsGen) return;
      _reportSessionExpired(background: background);
    } on Object {
      // The history button is optional. A failed read leaves it out.
    }
  }

  void _clearCard() {
    _page = null;
    _logs = null;
    _gallery = null;
    _ownLogs = const [];
    _logsPage = 1;
    _logsExhausted = false;
    _loadingLogs = false;
    _loadingMore = false;
    _loadingGallery = false;
    _logsError = null;
    _moreError = null;
    _galleryError = null;
    _logsGen++;
    _galleryGen++;
    _ownLogsGen++;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
