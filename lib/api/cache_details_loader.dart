import 'cache_details.dart';

/// What one card open can show before the site answers.
class CachedCacheCard {
  const CachedCacheCard({this.details, this.logs, this.gallery});

  final CacheDetails? details;
  final List<CacheLog>? logs;
  final List<CacheImage>? gallery;
}

/// The fetches the cache card needs, kept apart from the whole client so the
/// card can be built and tested without a website session.
abstract interface class CacheDetailsLoader {
  /// The card already held for [geocode], or null when this run holds none.
  CachedCacheCard? cachedCard(String geocode);

  /// The cache page's facts, description and attachments.
  Future<CacheDetails> loadCacheDetails(String geocode, {bool refresh = false});

  /// The logbook, 25 at a time; [logPage] is the 1-based page number.
  Future<List<CacheLog>> loadLogs(
    CacheDetails page, {
    bool refresh = false,
    int logPage = 1,
  });

  /// The gallery page's photos.
  Future<List<CacheImage>> loadGallery(
    CacheDetails page, {
    bool refresh = false,
  });
}
