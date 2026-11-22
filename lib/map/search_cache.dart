import 'package:geocache/api/cache.dart';
import 'package:geocache/api/geocaching_client.dart';

/// One stored search answer: the box that was asked for and when.
class _Entry {
  _Entry(this.box, this.caches, this.at);

  final SearchBox box;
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

  /// The newest unexpired answer whose box contains [view], or null.
  List<Cache>? lookup(SearchBox view, DateTime now) {
    for (final entry in _entries.reversed) {
      if (now.difference(entry.at) > ttl) continue;
      if (entry.box.contains(view)) return entry.caches;
    }
    return null;
  }

  /// Stores [caches] as the answer for [searched].
  void store(SearchBox searched, List<Cache> caches, DateTime now) {
    _entries.removeWhere((entry) => now.difference(entry.at) > ttl);
    _entries.add(_Entry(searched, caches, now));
    while (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
  }
}
