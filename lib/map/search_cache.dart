import 'package:geocache/api/cache.dart';
import 'package:geocache/api/geocaching_client.dart';

/// One stored search answer: the ground it may answer, when, and its pins.
class _Entry {
  _Entry(this.covered, this.caches, this.at);

  final SearchBox covered;
  final List<Cache> caches;
  final DateTime at;
}

/// The last few viewport searches, kept briefly.
///
/// The map searches a box larger than the screen, so panning back over ground
/// already seen is answered here instead of with another request. The site
/// rate-limits aggressive clients; this is the first defence.
class SearchCache {
  SearchCache({this.ttl = const Duration(minutes: 10), this.maxEntries = 8});

  /// How long an answer stays usable.
  final Duration ttl;

  /// How many searched boxes are kept, oldest evicted first.
  final int maxEntries;

  final List<_Entry> _entries = [];

  /// The newest unexpired answer whose covered ground holds [view], or null.
  List<Cache>? lookup(SearchBox view, DateTime now) {
    for (final entry in _entries.reversed) {
      if (now.difference(entry.at) > ttl) continue;
      if (entry.covered.contains(view)) return entry.caches;
    }
    return null;
  }

  /// Stores [caches] as the answer for the ground [covered].
  ///
  /// The map asks for a box larger than the view, but a capped answer may be
  /// trusted for that view alone: its nearest caches stop short of the box's
  /// edge, so a pan into the rest of the box needs its own search.
  void store(SearchBox covered, List<Cache> caches, DateTime now) {
    _entries.removeWhere((entry) => now.difference(entry.at) > ttl);
    _entries.add(_Entry(covered, caches, now));
    while (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
  }
}
