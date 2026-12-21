import 'package:geocache/api/cache.dart';

/// Whether the filter keeps found caches, unfound caches or both.
enum CacheFoundFilter { all, yes, no }

/// Whether the filter keeps Premium-only caches, ordinary caches or both.
enum CachePremiumFilter { all, premiumOnly, notPremiumOnly }

const _knownStatuses = {
  CacheStatus.active,
  CacheStatus.disabled,
  CacheStatus.archived,
};

/// The local filter applied to loaded map caches.
class CacheFilter {
  const CacheFilter({
    this.typeIds,
    this.minDifficulty = 1,
    this.maxDifficulty = 5,
    this.minTerrain = 1,
    this.maxTerrain = 5,
    this.statuses = _knownStatuses,
    this.found = CacheFoundFilter.all,
    this.premium = CachePremiumFilter.all,
  });

  /// Selected cache type ids, or null for all types.
  final Set<int>? typeIds;

  final double minDifficulty;
  final double maxDifficulty;
  final double minTerrain;
  final double maxTerrain;
  final Set<CacheStatus> statuses;
  final CacheFoundFilter found;
  final CachePremiumFilter premium;

  bool get _allStatuses => _knownStatuses.every(statuses.contains);

  /// The number of non-default filter groups.
  int get activeCount {
    var count = 0;
    if (typeIds != null) count++;
    if (minDifficulty != 1 || maxDifficulty != 5) count++;
    if (minTerrain != 1 || maxTerrain != 5) count++;
    if (!_allStatuses) count++;
    if (found != CacheFoundFilter.all) count++;
    if (premium != CachePremiumFilter.all) count++;
    return count;
  }

  /// Whether every filter dimension is at its default.
  bool get isDefault => activeCount == 0;

  bool matches(Cache cache) {
    final selectedTypes = typeIds;
    if (selectedTypes != null &&
        (cache.typeId == null || !selectedTypes.contains(cache.typeId))) {
      return false;
    }
    if (!_inRange(cache.difficulty, minDifficulty, maxDifficulty)) return false;
    if (!_inRange(cache.terrain, minTerrain, maxTerrain)) return false;
    if (cache.status == CacheStatus.unknown) {
      if (!_allStatuses) return false;
    } else if (!statuses.contains(cache.status)) {
      return false;
    }
    if (found == CacheFoundFilter.yes && !cache.userFound) return false;
    if (found == CacheFoundFilter.no && cache.userFound) return false;
    if (premium == CachePremiumFilter.premiumOnly && !cache.premiumOnly) {
      return false;
    }
    if (premium == CachePremiumFilter.notPremiumOnly && cache.premiumOnly) {
      return false;
    }
    return true;
  }

  List<Cache> apply(Iterable<Cache> caches) => [
    for (final cache in caches)
      if (matches(cache)) cache,
  ];

  bool _inRange(double? value, double min, double max) {
    if (value == null) return min == 1 && max == 5;
    return value >= min && value <= max;
  }
}
