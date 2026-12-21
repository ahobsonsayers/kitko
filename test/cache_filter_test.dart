import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/map/cache_filter.dart';

void main() {
  Cache cache({
    String code = 'GC1',
    int? typeId = 2,
    double? difficulty = 2.5,
    double? terrain = 3.0,
    CacheStatus status = CacheStatus.active,
    bool found = false,
    bool premiumOnly = false,
    bool hasCoordinates = true,
  }) => Cache(
    geocode: code,
    name: code,
    typeId: typeId,
    typeName: Cache.types[typeId]?.name ?? 'Cache',
    lat: hasCoordinates ? 51.45 : 0,
    lon: hasCoordinates ? -2.59 : 0,
    hasCoordinates: hasCoordinates,
    difficulty: difficulty,
    terrain: terrain,
    status: status,
    userFound: found,
    premiumOnly: premiumOnly,
  );

  test('the default filter keeps located, locked and unknown rows', () {
    const filter = CacheFilter();
    expect(filter.matches(cache()), isTrue);
    expect(
      filter.matches(
        cache(code: 'GCPREM', premiumOnly: true, hasCoordinates: false),
      ),
      isTrue,
    );
    expect(
      filter.matches(
        cache(
          code: 'GCUNKNOWN',
          difficulty: null,
          terrain: null,
          status: CacheStatus.unknown,
        ),
      ),
      isTrue,
    );
  });

  test('the default filter reports itself as default', () {
    expect(const CacheFilter().isDefault, isTrue);
    expect(const CacheFilter().activeCount, 0);
    for (final changed in [
      const CacheFilter(typeIds: {2}),
      const CacheFilter(minDifficulty: 2),
      const CacheFilter(maxDifficulty: 4),
      const CacheFilter(minTerrain: 2),
      const CacheFilter(maxTerrain: 4),
      const CacheFilter(statuses: {CacheStatus.active}),
      const CacheFilter(found: CacheFoundFilter.yes),
      const CacheFilter(premium: CachePremiumFilter.premiumOnly),
    ]) {
      expect(changed.isDefault, isFalse);
      expect(changed.activeCount, 1);
    }
    expect(
      const CacheFilter(
        typeIds: {2},
        minDifficulty: 2,
        maxTerrain: 4,
        statuses: {CacheStatus.active},
        found: CacheFoundFilter.no,
        premium: CachePremiumFilter.premiumOnly,
      ).activeCount,
      6,
    );
  });

  test('type filtering uses the selected ids', () {
    const filter = CacheFilter(typeIds: {2, 6});
    expect(filter.matches(cache(typeId: 2)), isTrue);
    expect(filter.matches(cache(typeId: 6)), isTrue);
    expect(filter.matches(cache(typeId: 8)), isFalse);
    expect(filter.matches(cache(typeId: null)), isFalse);
  });

  test('difficulty and terrain ranges include their boundaries', () {
    final row = cache(difficulty: 2.5, terrain: 4.0);
    expect(
      const CacheFilter(minDifficulty: 2.5, maxDifficulty: 3.0).matches(row),
      isTrue,
    );
    expect(
      const CacheFilter(minDifficulty: 3.0, maxDifficulty: 5.0).matches(row),
      isFalse,
    );
    expect(
      const CacheFilter(minTerrain: 4.0, maxTerrain: 5.0).matches(row),
      isTrue,
    );
    expect(
      const CacheFilter(minTerrain: 1.0, maxTerrain: 3.5).matches(row),
      isFalse,
    );
  });

  test('unknown ratings stay only while their range is full', () {
    final row = cache(difficulty: null, terrain: null);
    expect(const CacheFilter().matches(row), isTrue);
    expect(const CacheFilter(minDifficulty: 2.0).matches(row), isFalse);
    expect(const CacheFilter(maxTerrain: 4.0).matches(row), isFalse);
  });

  test('status filtering keeps the selected chips', () {
    final active = cache(status: CacheStatus.active);
    final disabled = cache(status: CacheStatus.disabled);
    final archived = cache(status: CacheStatus.archived);
    const filter = CacheFilter(statuses: {CacheStatus.disabled});
    expect(filter.matches(disabled), isTrue);
    expect(filter.matches(active), isFalse);
    expect(filter.matches(archived), isFalse);
  });

  test('unknown status stays only while all three chips are selected', () {
    final unknown = cache(status: CacheStatus.unknown);
    expect(const CacheFilter().matches(unknown), isTrue);
    expect(
      const CacheFilter(statuses: {CacheStatus.active, CacheStatus.disabled})
          .matches(unknown),
      isFalse,
    );
  });

  test('found filters keep all, yes or no', () {
    final found = cache(found: true);
    final notFound = cache(found: false);
    expect(const CacheFilter().matches(found), isTrue);
    expect(const CacheFilter().matches(notFound), isTrue);
    expect(
      const CacheFilter(found: CacheFoundFilter.yes).matches(found),
      isTrue,
    );
    expect(
      const CacheFilter(found: CacheFoundFilter.yes).matches(notFound),
      isFalse,
    );
    expect(
      const CacheFilter(found: CacheFoundFilter.no).matches(found),
      isFalse,
    );
    expect(
      const CacheFilter(found: CacheFoundFilter.no).matches(notFound),
      isTrue,
    );
  });

  test('premium filters keep only or hide premium caches', () {
    final premium = cache(premiumOnly: true);
    final ordinary = cache(premiumOnly: false);
    expect(const CacheFilter().matches(premium), isTrue);
    expect(const CacheFilter().matches(ordinary), isTrue);
    const onlyPremium = CacheFilter(premium: CachePremiumFilter.premiumOnly);
    expect(onlyPremium.matches(premium), isTrue);
    expect(onlyPremium.matches(ordinary), isFalse);
    const noPremium = CacheFilter(premium: CachePremiumFilter.notPremiumOnly);
    expect(noPremium.matches(premium), isFalse);
    expect(noPremium.matches(ordinary), isTrue);
  });

  test('apply keeps input order and drops non-matches', () {
    final first = cache(code: 'GC1', typeId: 2);
    final second = cache(code: 'GC2', typeId: 6);
    final third = cache(code: 'GC3', typeId: 2);
    const filter = CacheFilter(typeIds: {2});
    final result = filter.apply([first, second, third]);
    expect(result.map((cache) => cache.geocode), ['GC1', 'GC3']);
    expect(result.first, same(first));
    expect(result.last, same(third));
  });
}
