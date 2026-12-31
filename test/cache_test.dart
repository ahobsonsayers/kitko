import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache.dart';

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
    expect(results.first.premiumOnly, isFalse);
    expect(results[1].premiumOnly, isTrue);
    expect(results.first.difficulty, 1.5);
    expect(results.first.terrain, 2.0);
    expect(results.first.status, CacheStatus.active);
    expect(results[1].difficulty, 3.0);
    expect(results[1].terrain, 1.5);
  });

  test('cacheStatus maps active, disabled and archived', () {
    Cache parse(Object? raw) => Cache.fromJson({
      'code': 'GCSTATUS',
      'geocacheType': 2,
      'cacheStatus': raw,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });

    expect(parse(0).status, CacheStatus.active);
    expect(parse(1).status, CacheStatus.disabled);
    expect(parse(2).status, CacheStatus.archived);
    expect(parse(99).status, CacheStatus.unknown);
    expect(parse('active').status, CacheStatus.unknown);
    expect(parse(double.infinity).status, CacheStatus.unknown);
    expect(parse(null).status, CacheStatus.unknown);
  });

  test('bad difficulty or terrain is null without dropping the cache', () {
    final cache = Cache.fromJson({
      'code': 'GCBADDT',
      'geocacheType': 2,
      'difficulty': 'hard',
      'terrain': double.infinity,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });

    expect(cache.difficulty, isNull);
    expect(cache.terrain, isNull);
    expect(cache.lat, 51.0);
    expect(cache.lon, -2.0);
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

  test('a map search row may omit coordinates for a premium cache', () {
    final cache = Cache.fromJson({
      'code': 'GCPREM',
      'name': 'Members Only',
      'geocacheType': 8,
      'premiumOnly': true,
      'userFound': true,
    }, allowMissingPremiumCoordinates: true);
    expect(cache.hasCoordinates, isFalse);
    expect(cache.premiumOnly, isTrue);
    expect(cache.typeName, 'Unknown (Mystery)');
    expect(cache.userFound, isTrue);
  });

  test('a non-premium row still needs coordinates', () {
    expect(
      () => Cache.fromJson({
        'code': 'GCNONE',
        'geocacheType': 2,
      }, allowMissingPremiumCoordinates: true),
      throwsA(isA<FormatException>()),
    );
  });

  test('a premium row with malformed coordinates is still dropped', () {
    expect(
      () => Cache.fromJson({
        'code': 'GCPREM',
        'geocacheType': 8,
        'premiumOnly': true,
        'postedCoordinates': '51.45,-2.59',
      }, allowMissingPremiumCoordinates: true),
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

  test('parses the user found and did-not-find flags', () {
    final dnf = Cache.fromJson({
      'code': 'GCDNF',
      'name': 'A DNF',
      'geocacheType': 2,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
      'userFound': false,
      'userDidNotFind': true,
    });
    expect(dnf.userFound, isFalse);
    expect(dnf.userDidNotFind, isTrue);

    final found = Cache.fromJson({
      'code': 'GCFOUND',
      'name': 'Found',
      'geocacheType': 2,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
      'userFound': true,
      'userDidNotFind': true,
    });
    expect(found.userFound, isTrue);
    expect(found.userDidNotFind, isTrue);
  });

  test('missing status flags default to false', () {
    final cache = Cache.fromJson({
      'code': 'GCNONE',
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });
    expect(cache.userFound, isFalse);
    expect(cache.userDidNotFind, isFalse);
  });

  test('an unresolved cache carries a name but no map position', () {
    final cache = Cache.unresolved('GCDNF', name: 'A DNF');
    expect(cache.geocode, 'GCDNF');
    expect(cache.name, 'A DNF');
    expect(cache.hasCoordinates, isFalse);
  });

  test('the search result carries its favourite points', () {
    final cache = Cache.fromJson({
      'code': 'GCFAV',
      'name': 'Favourite',
      'geocacheType': 2,
      'favoritePoints': 12,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });
    expect(cache.favoritePoints, 12);

    final none = Cache.fromJson({
      'code': 'GCFAV2',
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
    });
    expect(none.favoritePoints, isNull);
  });

  test('user corrected coordinates win over posted coordinates', () {
    final cache = Cache.fromJson({
      'code': 'GCCORR',
      'name': 'Mystery',
      'geocacheType': 8,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
      'userCorrectedCoordinates': {'latitude': 52.0, 'longitude': -3.0},
    });
    expect(cache.lat, 52.0);
    expect(cache.lon, -3.0);
  });

  test('corrected coordinates work when posted coordinates are missing', () {
    final cache = Cache.fromJson({
      'code': 'GCCORR2',
      'name': 'Mystery',
      'geocacheType': 8,
      'premiumOnly': true,
      'userCorrectedCoordinates': {'latitude': 52.0, 'longitude': -3.0},
    }, allowMissingPremiumCoordinates: true);
    expect(cache.lat, 52.0);
    expect(cache.lon, -3.0);
    expect(cache.hasCoordinates, isTrue);
  });

  test('malformed corrected coordinates fall back to posted coordinates', () {
    final cache = Cache.fromJson({
      'code': 'GCCORR3',
      'name': 'Mystery',
      'geocacheType': 8,
      'postedCoordinates': {'latitude': 51.0, 'longitude': -2.0},
      'userCorrectedCoordinates': {'latitude': 'bad', 'longitude': -3.0},
    });
    expect(cache.lat, 51.0);
    expect(cache.lon, -2.0);
  });

  test('copyWith keeps the fields it does not change', () {
    const cache = Cache(
      geocode: 'GCFAV',
      name: 'Favourite',
      typeId: 8,
      typeName: 'Unknown (Mystery)',
      lat: 0,
      lon: 0,
      hasCoordinates: false,
      premiumOnly: true,
      favoritePoints: 7,
      estimatedDistanceMeters: 700,
      difficulty: 2.5,
      terrain: 3.0,
      status: CacheStatus.disabled,
    );

    final changed = cache.copyWith(userFound: true);
    expect(changed.hasCoordinates, isFalse);
    expect(changed.premiumOnly, isTrue);
    expect(changed.favoritePoints, 7);
    expect(changed.estimatedDistanceMeters, 700);
    expect(changed.difficulty, 2.5);
    expect(changed.terrain, 3.0);
    expect(changed.status, CacheStatus.disabled);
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

  const logged = Cache(
    geocode: 'GC1',
    name: 'A cache',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 51.4,
    lon: -2.5,
  );

  test('copyWith keeps the cache and changes only the flags', () {
    final changed = logged.copyWith(userFound: true);

    expect(changed.geocode, 'GC1');
    expect(changed.name, 'A cache');
    expect(changed.typeId, 2);
    expect(changed.lat, 51.4);
    expect(changed.userFound, isTrue);
    expect(changed.userDidNotFind, isFalse);
  });

  test('afterLog marks a find', () {
    for (final typeId in [2, 10, 11]) {
      final changed = logged.copyWith(userDidNotFind: true).afterLog(typeId);
      expect(changed.userFound, isTrue, reason: 'type $typeId');
      expect(changed.userDidNotFind, isFalse, reason: 'type $typeId');
    }
  });

  test('afterLog marks a DNF and keeps a find', () {
    final dnf = logged.afterLog(3);
    expect(dnf.userDidNotFind, isTrue);
    expect(dnf.userFound, isFalse);

    final found = logged.copyWith(userFound: true).afterLog(3);
    expect(found.userFound, isTrue);
  });

  test('afterLog leaves a note alone', () {
    final changed = logged.afterLog(4);

    expect(identical(changed, logged), isTrue);
  });

  test('a log state change can clear a find', () {
    const found = Cache(
      geocode: 'GC1',
      name: 'x',
      typeId: 2,
      typeName: 'T',
      lat: 1,
      lon: 2,
      userFound: true,
    );

    final cleared = found.withLogState(found: false, dnf: true);

    expect(cleared.userFound, isFalse);
    expect(cleared.userDidNotFind, isTrue);
    expect(cleared.geocode, 'GC1');
  });
}
