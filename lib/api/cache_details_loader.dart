import 'cache_details.dart';

/// The fetches the cache card needs, kept apart from the whole client so the
/// card can be built and tested without a website session.
abstract interface class CacheDetailsLoader {
  /// The cache page's facts, description and attachments.
  Future<CacheDetails> loadCacheDetails(String geocode, {bool refresh = false});

  /// The logbook, 25 at a time; [start] is how many are already loaded.
  Future<List<CacheLog>> loadLogs(
    CacheDetails page, {
    bool refresh = false,
    int start = 0,
  });

  /// The gallery page's photos.
  Future<List<CacheImage>> loadGallery(
    CacheDetails page, {
    bool refresh = false,
  });
}
