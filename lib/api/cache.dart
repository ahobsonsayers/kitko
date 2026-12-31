import 'package:kitko/api/log_kind.dart';

/// The site's cache availability.
enum CacheStatus { active, disabled, archived, unknown }

/// A geocache as returned by the geocaching.com search API.
///
/// Field values come from the site's search API. The user's own log status is
/// kept so the map and the account lists agree.
class Cache {
  const Cache({
    required this.geocode,
    required this.name,
    required this.typeId,
    required this.typeName,
    required this.lat,
    required this.lon,
    this.userFound = false,
    this.userDidNotFind = false,
    this.hasCoordinates = true,
    this.favoritePoints,
    this.premiumOnly = false,
    this.estimatedDistanceMeters,
    this.difficulty,
    this.terrain,
    this.status = CacheStatus.unknown,
  });

  /// A row whose cache page could not be read: shown in a list, never on the
  /// map or in a distance calculation.
  factory Cache.unresolved(String geocode, {String? name}) => Cache(
    geocode: geocode,
    name: name == null || name.isEmpty ? geocode : name,
    typeId: null,
    typeName: 'Cache',
    lat: 0,
    lon: 0,
    hasCoordinates: false,
  );

  final String geocode;
  final String name;

  /// The site's numeric waypoint-type id, or null when unusable.
  final int? typeId;
  final String typeName;
  final double lat;
  final double lon;

  /// Whether any find log exists. This wins over [userDidNotFind], matching
  /// the order the site's own marker uses.
  final bool userFound;

  /// Whether a Did Not Find log exists.
  final bool userDidNotFind;

  /// Whether [lat] and [lon] point at a real cache.
  final bool hasCoordinates;

  /// The site's favourite-point count, when the search result carries it.
  final int? favoritePoints;

  /// Whether the cache is for Premium members only. The site withholds its
  /// coordinates and details from a basic account, so such a cache can exist
  /// without a map position.
  final bool premiumOnly;

  /// A distance estimated from the search result order when the site hides
  /// the coordinates of a Premium-only cache.
  final double? estimatedDistanceMeters;

  /// The site's difficulty rating, when the search result carries it.
  final double? difficulty;

  /// The site's terrain rating, when the search result carries it.
  final double? terrain;

  /// Whether the cache is active, disabled or archived.
  final CacheStatus status;

  /// Throws [FormatException] when the coordinates are missing, not numeric
  /// or not finite: callers skip such entries rather than pin at lat/lon 0.
  ///
  /// A map search may pass [allowMissingPremiumCoordinates] to keep a Premium
  /// row whose coordinates the site withheld. Malformed coordinates still
  /// throw.
  factory Cache.fromJson(
    Map<String, dynamic> json, {
    bool allowMissingPremiumCoordinates = false,
  }) {
    final premiumOnly = json['premiumOnly'] == true;
    final typeId = _int(json['geocacheType']);
    final rawName = json['name'];
    final rawCode = json['code'];
    final rawPosted = json['postedCoordinates'];
    final rawCorrected = json['userCorrectedCoordinates'];
    final posted = _coordinates(rawPosted);
    final corrected = _coordinates(rawCorrected);
    final useCorrected = corrected.lat != null && corrected.lon != null;
    final chosen = useCorrected ? corrected : posted;
    final lat = chosen.lat;
    final lon = chosen.lon;
    final coordinateLessPremium =
        rawPosted == null &&
        rawCorrected == null &&
        allowMissingPremiumCoordinates &&
        premiumOnly;
    if (!coordinateLessPremium && (lat == null || lon == null)) {
      throw const FormatException('missing or invalid postedCoordinates');
    }
    return Cache(
      geocode: rawCode is String ? rawCode : '',
      name: rawName is String ? rawName : '',
      typeId: typeId,
      typeName: types[typeId]?.name ?? 'Cache',
      lat: lat ?? 0,
      lon: lon ?? 0,
      hasCoordinates: !coordinateLessPremium,
      userFound: json['userFound'] == true,
      userDidNotFind: json['userDidNotFind'] == true,
      premiumOnly: premiumOnly,
      favoritePoints: _int(json['favoritePoints']),
      difficulty: _rating(json['difficulty']),
      terrain: _rating(json['terrain']),
      status: _status(json['cacheStatus']),
    );
  }

  static int? _int(Object? raw) =>
      raw is num && raw.isFinite ? raw.toInt() : null;

  static ({double? lat, double? lon}) _coordinates(Object? raw) {
    if (raw is! Map) return (lat: null, lon: null);
    final rawLat = raw['latitude'];
    final rawLon = raw['longitude'];
    final lat = rawLat is num && rawLat.isFinite ? rawLat.toDouble() : null;
    final lon = rawLon is num && rawLon.isFinite ? rawLon.toDouble() : null;
    return (lat: lat, lon: lon);
  }

  static double? _rating(Object? raw) =>
      raw is num && raw.isFinite ? raw.toDouble() : null;

  static CacheStatus _status(Object? raw) {
    if (raw is! num || !raw.isFinite) return CacheStatus.unknown;
    return switch (raw.toInt()) {
      0 => CacheStatus.active,
      1 => CacheStatus.disabled,
      2 => CacheStatus.archived,
      _ => CacheStatus.unknown,
    };
  }

  /// The cache with its logged state changed and everything else kept.
  Cache copyWith({
    bool? userFound,
    bool? userDidNotFind,
    double? estimatedDistanceMeters,
  }) => Cache(
    geocode: geocode,
    name: name,
    typeId: typeId,
    typeName: typeName,
    lat: lat,
    lon: lon,
    userFound: userFound ?? this.userFound,
    userDidNotFind: userDidNotFind ?? this.userDidNotFind,
    hasCoordinates: hasCoordinates,
    favoritePoints: favoritePoints,
    premiumOnly: premiumOnly,
    estimatedDistanceMeters:
        estimatedDistanceMeters ?? this.estimatedDistanceMeters,
    difficulty: difficulty,
    terrain: terrain,
    status: status,
  );

  /// The cache with the state of my own logs, after an edit or a delete.
  ///
  /// Set from my whole log list, so it can clear a find that no longer exists.
  Cache withLogState({required bool found, required bool dnf}) =>
      copyWith(userFound: found, userDidNotFind: dnf);

  /// The cache after the user posted a log of [logTypeId].
  ///
  /// Finds win over a DNF, matching the site's own marker: Found it, Attended
  /// and Webcam Photo Taken are finds; a Did Not Find only shows when no find
  /// exists.
  Cache afterLog(int logTypeId) => switch (logTypeId) {
    _ when isFindLogType(logTypeId) => copyWith(
      userFound: true,
      userDidNotFind: false,
    ),
    3 => copyWith(userDidNotFind: true),
    _ => this,
  };

  /// Groundspeak public waypoint-type ids → display name and a one-line
  /// summary in our own words, from the site's own cache-type descriptions.
  static const types = <int, ({String name, String description})>{
    2: (
      name: 'Traditional Cache',
      description: 'A hidden container at the posted coordinates, with a logbook inside.',
    ),
    3: (
      name: 'Multi-cache',
      description: 'A route through two or more stages before reaching the final container.',
    ),
    4: (
      name: 'Virtual Cache',
      description:
          'Visit a place and complete a task or answer a question to log it.',
    ),
    5: (
      name: 'Letterbox Hybrid',
      description:
          'A hybrid that uses clues and usually carries a stamp for visitors.',
    ),
    6: (
      name: 'Event Cache',
      description: 'A meet-up at a set time and place; you log attendance, not a container.',
    ),
    8: (
      name: 'Unknown (Mystery)',
      description: 'A puzzle or hidden information leads to the real coordinates or final.',
    ),
    9: (
      name: 'Project APE Cache',
      description:
          'A rare legacy cache from the 2001 Planet of the Apes promotion.',
    ),
    11: (
      name: 'Webcam Cache',
      description: 'Stand in view of a public webcam and use its image as your log proof.',
    ),
    12: (
      name: 'Locationless (Reverse)',
      description: 'Find and photograph a specified kind of object, then report where it is.',
    ),
    13: (
      name: 'Cache In Trash Out Event',
      description:
          'An outdoor clean-up event that improves the places we cache in.',
    ),
    137: (
      name: 'Earthcache',
      description: 'A geological site where observation answers the logging questions; no container.',
    ),
    453: (
      name: 'Mega-Event',
      description: 'A large event with at least 500 attendees, often with several days of activities.',
    ),
    1304: (
      name: 'GPS Adventures Exhibit',
      description: 'A travelling maze exhibit that teaches GPS and geocaching through play.',
    ),
    1306: (
      name: 'Adventure Lab',
      description: 'A location-based tour: visit places, answer questions, and collect the stages.',
    ),
    1853: (
      name: 'Lab Cache',
      description: 'A location-based lab cache; visit the spots and answer the questions.',
    ),
    1858: (
      name: 'Wherigo Cache',
      description:
          'A GPS-driven adventure played with a cartridge in a Wherigo app.',
    ),
    7005: (
      name: 'Giga-Event',
      description: 'An enormous event with at least 5,000 attendees, usually drawing a global crowd.',
    ),
  };

  static const _unknownDescription =
      'A cache whose type is not recognised by this app.';

  String get typeDescription =>
      types[typeId]?.description ?? _unknownDescription;
}

final _gcCodePattern = RegExp(r'^GC[0-9A-HJKMNP-TV-Z]{1,5}$');

/// Whether [text] has the shape of a geocaching.com GC code.
bool isGcCode(String text) =>
    _gcCodePattern.hasMatch(text.trim().toUpperCase());
