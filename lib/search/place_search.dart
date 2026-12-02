import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A place found by the OpenStreetMap geocoder.
class Place {
  const Place({
    required this.name,
    required this.label,
    required this.lat,
    required this.lon,
  });

  final String name;
  final String label;
  final double lat;
  final double lon;
}

class PlaceSearchException implements Exception {
  PlaceSearchException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Searches OpenStreetMap's Nominatim service for places.
///
/// Nominatim allows no autocomplete: call this on submit only.
class PlaceSearch {
  PlaceSearch({http.Client? client, this.userAgent = 'geocache/1.0.0'})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String userAgent;

  static final _endpoint = Uri.parse(
    'https://nominatim.openstreetmap.org/search',
  );
  static const _timeout = Duration(seconds: 20);
  static const _unreadable = 'The place search sent a reply we could not read';

  Future<List<Place>> search(String query, {int limit = 5}) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            _endpoint.replace(
              queryParameters: {
                'format': 'jsonv2',
                'q': query,
                'limit': '$limit',
                'addressdetails': '1',
              },
            ),
            headers: {'User-Agent': userAgent},
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw PlaceSearchException('The place search timed out — try again');
    } on http.ClientException {
      throw PlaceSearchException('No connection — check your network');
    }

    if (response.statusCode != 200) {
      throw PlaceSearchException(
        'The place search failed (HTTP ${response.statusCode}) — try again',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
    } on FormatException {
      throw PlaceSearchException(_unreadable);
    }
    if (decoded is! List) {
      throw PlaceSearchException(_unreadable);
    }

    final places = <Place>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final lat = double.tryParse('${item['lat']}');
      final lon = double.tryParse('${item['lon']}');
      if (lat == null || lon == null) continue;
      final displayName = item['display_name'];
      final rawName = item['name'];
      final label = displayName is String ? displayName.trim() : '';
      final name = rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : label.split(',').first.trim();
      if (name.isEmpty) continue;
      places.add(Place(name: name, label: label, lat: lat, lon: lon));
    }
    return places;
  }
}
