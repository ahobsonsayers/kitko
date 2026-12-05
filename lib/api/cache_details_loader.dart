import 'cache_details.dart';

/// The fetches the cache card needs, kept apart from the whole client so the
/// card can be built and tested without a website session.
abstract interface class CacheDetailsLoader {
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
