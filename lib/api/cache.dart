/// A geocache as returned by the geocaching.com search API.
///
/// Field values come from the site's search API; premium-only information
/// (flags, membership gating) is intentionally not modeled and never shown
/// in the UI.
class Cache {
  const Cache({
    required this.geocode,
    required this.name,
    required this.typeId,
    required this.typeName,
    required this.lat,
    required this.lon,
  });

  final String geocode;
  final String name;

  /// The site's numeric waypoint-type id, or null when unusable.
  final int? typeId;
  final String typeName;
  final double lat;
  final double lon;

  /// Throws [FormatException] when the coordinates are missing, not numeric
  /// or not finite: callers skip such entries rather than pin at lat/lon 0.
  factory Cache.fromJson(Map<String, dynamic> json) {
    final coords = json['postedCoordinates'];
    final rawLat = coords is Map<String, dynamic> ? coords['latitude'] : null;
    final rawLon = coords is Map<String, dynamic> ? coords['longitude'] : null;
    if (rawLat is! num ||
        rawLon is! num ||
        !rawLat.isFinite ||
        !rawLon.isFinite) {
      throw const FormatException('missing or invalid postedCoordinates');
    }
    final rawType = json['geocacheType'];
    final typeId = rawType is num && rawType.isFinite ? rawType.toInt() : null;
    final rawName = json['name'];
    final rawCode = json['code'];
    return Cache(
      geocode: rawCode is String ? rawCode : '',
      name: rawName is String ? rawName : '',
      typeId: typeId,
      typeName: typeNames[typeId] ?? 'Cache',
      lat: rawLat.toDouble(),
      lon: rawLon.toDouble(),
    );
  }

  /// Groundspeak public waypoint-type ids → display names.
  static const typeNames = <int, String>{
    2: 'Traditional Cache',
    3: 'Multi-cache',
    4: 'Virtual Cache',
    5: 'Letterbox Hybrid',
    6: 'Event Cache',
    8: 'Unknown (Mystery)',
    9: 'Project APE Cache',
    11: 'Webcam Cache',
    12: 'Locationless (Reverse)',
    13: 'Cache In Trash Out Event',
    137: 'Earthcache',
    453: 'Mega-Event',
    1304: 'GPS Adventures Exhibit',
    1306: 'Adventure Lab',
    1853: 'Lab Cache',
    1858: 'Wherigo Cache',
    7005: 'Giga-Event',
  };
}
