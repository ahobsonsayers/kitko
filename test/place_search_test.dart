import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/search/place_search.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

void main() {
  test('sends the Nominatim query and reads places', () async {
    late Request sent;
    final search = PlaceSearch(
      client: MockClient((request) async {
        sent = request;
        return Response(
          jsonEncode([
            {
              'name': 'Bristol',
              'display_name':
                  'Bristol, City of Bristol, England, United Kingdom',
              'lat': '51.4538022',
              'lon': '-2.5972985',
            },
          ]),
          200,
        );
      }),
    );

    final places = await search.search('Bristol');

    expect(sent.url.host, 'nominatim.openstreetmap.org');
    expect(sent.url.queryParameters['q'], 'Bristol');
    expect(sent.url.queryParameters['format'], 'jsonv2');
    expect(sent.url.queryParameters['limit'], '5');
    expect(sent.url.queryParameters['addressdetails'], '1');
    expect(sent.headers['User-Agent'], isNotEmpty);
    expect(places.single.name, 'Bristol');
    expect(places.single.label, contains('City of Bristol'));
    expect(places.single.lat, 51.4538022);
    expect(places.single.lon, -2.5972985);
  });

  test('entries without usable coordinates are skipped', () async {
    final search = PlaceSearch(
      client: MockClient(
        (_) async => Response(
          jsonEncode([
            {'display_name': 'Broken', 'lat': 'nope', 'lon': '1'},
            {
              'name': 'Good',
              'display_name': 'Good, Somewhere',
              'lat': '1',
              'lon': '2',
            },
          ]),
          200,
        ),
      ),
    );

    final places = await search.search('Good');
    expect(places.map((place) => place.name), ['Good']);
  });

  test('an empty answer is an empty list', () async {
    final search = PlaceSearch(
      client: MockClient((_) async => Response('[]', 200)),
    );
    expect(await search.search('nowhere'), isEmpty);
  });

  test('a failed request is reported', () async {
    final search = PlaceSearch(
      client: MockClient((_) async => Response('busy', 429)),
    );
    expect(
      () => search.search('Bristol'),
      throwsA(isA<PlaceSearchException>()),
    );
  });

  test('unreadable JSON is reported, not thrown raw', () async {
    final search = PlaceSearch(
      client: MockClient((_) async => Response('<html>', 200)),
    );
    expect(
      () => search.search('Bristol'),
      throwsA(isA<PlaceSearchException>()),
    );
  });
}
