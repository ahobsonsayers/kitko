import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:kitko/app_version.dart';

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

/// Searches Photon, an OpenStreetMap geocoder built for search-as-you-type.
class PlaceSearch {
  PlaceSearch({http.Client? client, String? userAgent})
    : _client = client ?? http.Client(),
      _ownsClient = client == null,
      userAgent = userAgent ?? clientUserAgent;

  final http.Client _client;
  final bool _ownsClient;
  final String userAgent;

  static final _endpoint = Uri.parse('https://photon.komoot.io/api/');
  static const _timeout = Duration(seconds: 8);
  static const _unreadable = 'The place search sent a reply we could not read';

  void close() {
    if (_ownsClient) _client.close();
  }

  Future<List<Place>> search(String query, {int limit = 5}) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            _endpoint.replace(
              queryParameters: {'q': query, 'limit': '$limit', 'lang': 'en'},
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
    if (decoded is! Map) throw PlaceSearchException(_unreadable);
    final features = decoded['features'];
    if (features is! List) throw PlaceSearchException(_unreadable);

    final places = <Place>[];
    for (final item in features) {
      if (item is! Map) continue;
      final place = _place(item);
      if (place != null) places.add(place);
    }
    return places;
  }

  Place? _place(Map feature) {
    final geometry = feature['geometry'];
    final coordinates = geometry is Map ? geometry['coordinates'] : null;
    if (coordinates is! List || coordinates.length < 2) return null;
    final lon = coordinates[0];
    final lat = coordinates[1];
    if (lon is! num || lat is! num) return null;

    final properties = feature['properties'];
    if (properties is! Map) return null;

    String? text(Object? value) {
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    final street = text(properties['street']);
    final house = text(properties['housenumber']);
    final city = text(properties['city']);
    final county = text(properties['county']);
    final state = text(properties['state']);
    final country = text(properties['country']);
    String? streetLine;
    if (street != null) {
      streetLine = house == null ? street : '$house $street';
    }
    final name =
        text(properties['name']) ??
        streetLine ??
        city ??
        county ??
        state ??
        country;
    if (name == null) return null;

    final parts = <String>[];
    for (final part in [streetLine, city, county, state, country]) {
      if (part == null) continue;
      if (part.toLowerCase() == name.toLowerCase()) continue;
      if (parts.any((p) => p.toLowerCase() == part.toLowerCase())) continue;
      parts.add(part);
    }

    return Place(
      name: name,
      label: parts.isEmpty ? name : parts.join(', '),
      lat: lat.toDouble(),
      lon: lon.toDouble(),
    );
  }
}
