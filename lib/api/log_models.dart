/// What the site's log page says about logging this cache.
class LogFormInfo {
  const LogFormInfo({
    required this.logTypes,
    this.totalTrackables = 0,
    this.trackables = const [],
  });

  final List<int> logTypes;
  final int totalTrackables;

  /// The first twenty trackables in the user's inventory.
  final List<InventoryTrackable> trackables;
}

/// One trackable the user carries, as the inventory reports it.
class InventoryTrackable {
  const InventoryTrackable({required this.referenceCode, required this.name});

  final String referenceCode;
  final String name;
}

enum TrackableActionKind { none, visit, drop }

class TrackableAction {
  const TrackableAction(this.referenceCode, this.kind);

  final String referenceCode;
  final TrackableActionKind kind;
}

/// The fields the create call sends. Photos upload after it.
class LogDraft {
  const LogDraft({
    required this.geocode,
    required this.typeId,
    required this.date,
    required this.markdown,
    this.favorite = false,
    this.includeFavorite = false,
    this.trackables = const [],
    this.imageGuids = const [],
  });

  final String geocode;
  final int typeId;
  final DateTime date;
  final String markdown;
  final bool favorite;

  /// Whether the write body includes usedFavoritePoint. c:geo sends it only
  /// for premium accounts.
  final bool includeFavorite;
  final List<TrackableAction> trackables;

  /// The photos already on the log, kept by an edit. Empty when creating.
  final List<String> imageGuids;
}

/// The site answered with a sentence a person can read.
class LogPostException implements Exception {
  const LogPostException(this.message, {this.statusCode = -1});

  final String message;
  final int statusCode;

  @override
  String toString() => message;
}
