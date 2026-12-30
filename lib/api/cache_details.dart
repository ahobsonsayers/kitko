/// Everything the cache page and its logbook add to a cache: the facts the
/// search API drops, the description, attachments and recent logs.
class CacheDetails {
  const CacheDetails({
    required this.geocode,
    this.difficulty,
    this.terrain,
    this.size,
    this.favoritePoints,
    this.owner,
    this.placedDate,
    this.shortDescriptionHtml = '',
    this.descriptionHtml = '',
    this.hint,
    this.attributes = const [],
    this.waypoints = const [],
    this.trackables = const [],
    this.galleryGuid,
    this.galleryCount,
    this.logCount,
    this.disabled = false,
    this.archived = false,
    this.userToken,
  });

  final String geocode;
  final double? difficulty;
  final double? terrain;
  final String? size;
  final int? favoritePoints;
  final String? owner;

  /// The site's own date text, shown unchanged.
  final String? placedDate;

  final String shortDescriptionHtml;
  final String descriptionHtml;
  final String? hint;
  final List<CacheAttribute> attributes;
  final List<CacheWaypoint> waypoints;
  final List<CacheTrackable> trackables;

  /// The gallery page's id on the cache page, absent when there is no gallery.
  final String? galleryGuid;
  final int? galleryCount;

  /// Every log on the cache, from the page's own counts.
  final int? logCount;

  final bool disabled;
  final bool archived;

  /// The token the logbook endpoint needs, read from the page.
  final String? userToken;
}

class CacheAttribute {
  const CacheAttribute({
    required this.label,
    this.iconUrl,
    this.negative = false,
  });

  final String label;
  final String? iconUrl;

  /// The site's "not" variant of the attribute, e.g. "Not wheelchair
  /// accessible", which it serves as the same icon with a `-no` suffix.
  final bool negative;
}

class CacheWaypoint {
  const CacheWaypoint({
    required this.name,
    this.type,
    required this.coordinatesText,
    required this.lat,
    required this.lon,
    this.note,
  });

  final String name;
  final String? type;
  final String coordinatesText;
  final double lat;
  final double lon;
  final String? note;
}

class CacheTrackable {
  const CacheTrackable({required this.name, this.code, required this.url});

  final String name;
  final String? code;
  final String url;
}

class CacheImage {
  const CacheImage({
    required this.url,
    this.caption,
    this.guid,
    this.description,
  });

  final String url;
  final String? caption;

  /// The site's image id on a log image, absent on gallery and description images.
  final String? guid;
  final String? description;
}

class CacheLog {
  const CacheLog({
    required this.type,
    required this.author,
    required this.date,
    required this.text,
    this.images = const [],
    this.code = '',
    this.favorite = false,
    this.imageGuids = const [],
  });

  /// The site's log type name, e.g. "Found it".
  final String type;
  final String author;

  /// The site's raw visit date text.
  final String date;

  /// The site's log text, which may carry HTML.
  final String text;
  final List<CacheImage> images;

  /// The site's own code for this log, e.g. "GL1", used to edit or delete it.
  final String code;

  /// Whether the log spent a favourite point.
  final bool favorite;

  /// The ids of the photos already attached, used to keep them on an edit.
  final List<String> imageGuids;
}

class CacheDetailsException implements Exception {
  CacheDetailsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The cache page exists but its details are gated; Retry cannot help.
class PremiumOnlyException extends CacheDetailsException {
  PremiumOnlyException() : super('Details are for Premium members only');
}

/// The cache page answered 404, so the cache is gone rather than unreachable.
class CacheGoneException extends CacheDetailsException {
  CacheGoneException(String geocode) : super('No cache with code $geocode');
}
