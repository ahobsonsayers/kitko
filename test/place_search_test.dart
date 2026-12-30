import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/app_version.dart';
import 'package:kitko/search/place_search.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

void main() {
  test('sends the Photon query and reads a place', () async {
    late Request sent;
    final search = PlaceSearch(
      client: MockClient((request) async {
        sent = request;
        return Response(
          jsonEncode({
            'features': [
              {
                'geometry': {
                  'type': 'Point',
                  'coordinates': [-2.5972985, 51.4538022],
                },
                'properties': {
                  'name': 'Bristol',
                  'city': 'Bristol',
                  'county': 'City of Bristol',
                  'state': 'England',
                  'country': 'United Kingdom',
                  'osm_key': 'place',
                  'osm_value': 'city',
                },
              },
            ],
          }),
          200,
        );
      }),
    );

    final places = await search.search('Bristol');

    expect(sent.url.host, 'photon.komoot.io');
    expect(sent.url.path, '/api/');
    expect(sent.url.queryParameters['q'], 'Bristol');
    expect(sent.url.queryParameters['limit'], '5');
    expect(sent.url.queryParameters['lang'], 'en');
    expect(sent.headers['User-Agent'], clientUserAgent);
    expect(places.single.name, 'Bristol');
    expect(places.single.label, 'City of Bristol, England, United Kingdom');
    expect(places.single.lat, 51.4538022);
    expect(places.single.lon, -2.5972985);
  });

  test('entries without usable coordinates are skipped', () async {
    final search = PlaceSearch(
      client: MockClient(
        (_) async => Response(
          jsonEncode({
            'features': [
              {
                'geometry': null,
                'properties': {'name': 'Broken geometry'},
              },
              {
                'geometry': {
                  'coordinates': ['1', '2'],
                },
                'properties': {'name': 'Broken coordinates'},
              },
              {
                'geometry': {
                  'coordinates': [2.0, 1.0],
                },
                'properties': {'name': 'Good'},
              },
            ],
          }),
          200,
        ),
      ),
    );

    final places = await search.search('Good');
    expect(places.map((place) => place.name), ['Good']);
  });

  test('an empty answer is an empty list', () async {
    final search = PlaceSearch(
      client: MockClient((_) async => Response('{"features": []}', 200)),
    );
    expect(await search.search('nowhere'), isEmpty);
  });

  test('failed, unreadable, and featureless replies are reported', () async {
    for (final (body, status) in [
      ('busy', 429),
      ('<html>', 200),
      ('{"nope": true}', 200),
    ]) {
      final search = PlaceSearch(
        client: MockClient((_) async => Response(body, status)),
      );
      await expectLater(
        search.search('Bristol'),
        throwsA(isA<PlaceSearchException>()),
        reason: '$status $body',
      );
    }
  });
}
