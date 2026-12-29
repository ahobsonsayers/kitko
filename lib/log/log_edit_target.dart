/// One photo already on a log, as the edit form needs it.
class LogEditPhoto {
  const LogEditPhoto({
    required this.guid,
    required this.url,
    this.name = '',
    this.description = '',
  });

  final String guid;
  final String url;
  final String name;
  final String description;
}

/// One of my own logs, as the edit form needs it.
class LogEditTarget {
  const LogEditTarget({
    required this.code,
    required this.typeId,
    required this.date,
    required this.html,
    required this.favorite,
    this.photos = const [],
  });

  /// The site's code for the log, e.g. "GL1".
  final String code;
  final int typeId;
  final DateTime date;

  /// The site's HTML, converted back to rich text when the form opens.
  final String html;
  final bool favorite;

  /// The photos already on the log, to keep, edit or remove on save.
  final List<LogEditPhoto> photos;
}
