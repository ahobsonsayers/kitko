import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';

void main() {
  test('parses the API fixture results', () {
    final fixture = jsonDecode(
      File('test/fixtures/search_response.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final results = (fixture['results'] as List)
        .map((e) => Cache.fromJson(e as Map<String, dynamic>))
        .toList();

    expect(results.length, 3);
    expect(results.first.geocode, 'GC9XKQ1');
    expect(results.first.name, 'Riverside Walk');
    expect(results.first.typeName, 'Traditional Cache');
    expect(results.first.typeId, 2);
    expect(results.first.lat, 51.45451);
    expect(results.first.lon, -2.58791);
    expect(results[1].geocode, 'GC8MQR7J');
    expect(results[1].typeName, 'Unknown (Mystery)');
    expect(results[1].typeId, 8);
  });

  test('type ids use the site waypoint types', () {
    Cache parse(int type) => Cache.fromJson({
      'code': 'GCTEST',
      'geocacheType': type,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });

    expect(parse(9).typeName, 'Project APE Cache');
    expect(parse(12).typeName, 'Locationless (Reverse)');
    expect(parse(13).typeName, 'Cache In Trash Out Event');
    expect(parse(137).typeName, 'Earthcache');
    expect(parse(1304).typeName, 'GPS Adventures Exhibit');
    expect(parse(1858).typeName, 'Wherigo Cache');
  });

  test('unknown geocacheType falls back to "Cache"', () {
    final cache = Cache.fromJson({
      'code': 'GCTEST1',
      'name': 'Test',
      'geocacheType': 999999,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });
    expect(cache.typeName, 'Cache');
    expect(cache.typeId, 999999);
    expect(cache.typeDescription, isNotEmpty);
  });

  test('a missing geocacheType yields no type id', () {
    final cache = Cache.fromJson({
      'code': 'GCTEST4',
      'name': 'Test',
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });
    expect(cache.typeId, isNull);
    expect(cache.typeName, 'Cache');
  });

  test('drifted field types keep the pin: 2.0 type, non-string name', () {
    final cache = Cache.fromJson({
      'code': 'GCTEST2',
      'name': 12345,
      'geocacheType': 2.0,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });
    expect(cache.typeName, 'Traditional Cache');
    expect(cache.name, '');
  });

  test('a non-string code is dropped, not a crash', () {
    final cache = Cache.fromJson({
      'code': 12345,
      'name': 'Test',
      'geocacheType': 2,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });
    expect(cache.geocode, '');
  });

  test('fromJson rejects missing or non-numeric coordinates', () {
    expect(
      () => Cache.fromJson({'code': 'GCX'}),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => Cache.fromJson({
        'code': 'GCX',
        'postedCoordinates': {'latitude': 'not-a-number', 'longitude': 2.0},
      }),
      throwsA(isA<FormatException>()),
    );
  });

  test('fromJson rejects non-finite coordinates', () {
    expect(
      () => Cache.fromJson({
        'code': 'GCINF',
        'postedCoordinates': {'latitude': 1e999, 'longitude': -2.0},
      }),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => Cache.fromJson({
        'code': 'GCINF',
        'postedCoordinates': {'latitude': 51.0, 'longitude': 1e999},
      }),
      throwsA(isA<FormatException>()),
    );
  });

  test('a non-finite geocacheType falls back to "Cache"', () {
    final cache = Cache.fromJson({
      'code': 'GCTEST3',
      'name': 'Test',
      'geocacheType': 1e999,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });
    expect(cache.typeName, 'Cache');
    expect(cache.typeId, isNull);
  });
}
