import 'package:flutter/material.dart';
import 'package:kitko/api/log_kind.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

/// One kind of log the site offers, keyed by its numeric id.
///
/// A table, not an enum: the ids are the site's data and a new id must not
/// break the build.
class LogType {
  const LogType(
    this.id,
    this.label,
    this.icon, {
    this.kind = LogKind.other,
    this.confirms = false,
  });

  final int id;
  final String label;
  final IconData icon;

  /// What the log says about the cache.
  final LogKind kind;

  /// Whether the site counts this log as a find.
  bool get isFind => kind == LogKind.found;

  /// Whether the log reports a problem, so the form asks first.
  final bool confirms;

  static const all = <int, LogType>{
    2: LogType(2, 'Found it', PhosphorIconsFill.smiley, kind: LogKind.found),
    3: LogType(
      3,
      "Didn't find it",
      PhosphorIconsFill.smileySad,
      kind: LogKind.dnf,
    ),
    4: LogType(4, 'Write note', PhosphorIconsFill.notepad, kind: LogKind.note),
    5: LogType(5, 'Archive', PhosphorIconsFill.archive, confirms: true),
    7: LogType(
      7,
      'Reviewer attention',
      PhosphorIconsFill.flag,
      kind: LogKind.maintenance,
      confirms: true,
    ),

    9: LogType(9, 'Will attend', PhosphorIconsFill.calendarCheck),
    10: LogType(
      10,
      'Attended',
      PhosphorIconsFill.usersThree,
      kind: LogKind.found,
    ),
    11: LogType(
      11,
      'Webcam photo taken',
      PhosphorIconsFill.camera,
      kind: LogKind.found,
    ),
    12: LogType(12, 'Unarchive', PhosphorIconsFill.archiveBox),
    18: LogType(18, 'Post reviewer note', PhosphorIconsFill.sealCheck),
    22: LogType(
      22,
      'Temporarily disable listing',
      PhosphorIconsFill.pauseCircle,
    ),
    23: LogType(23, 'Enable listing', PhosphorIconsFill.playCircle),
    24: LogType(24, 'Publish listing', PhosphorIconsFill.uploadSimple),
    25: LogType(25, 'Retract listing', PhosphorIconsFill.arrowCounterClockwise),
    45: LogType(
      45,
      'Report a problem',
      PhosphorIconsFill.wrench,
      kind: LogKind.maintenance,
      confirms: true,
    ),
    46: LogType(
      46,
      'Owner maintenance',
      PhosphorIconsFill.wrench,
      kind: LogKind.maintenance,
    ),
    47: LogType(47, 'Update coordinates', PhosphorIconsFill.crosshair),
    74: LogType(74, 'Announcement', PhosphorIconsFill.megaphone),
    76: LogType(76, 'Submit for review', PhosphorIconsFill.paperPlaneTilt),
  };

  static LogType? of(int id) => all[id];

  /// The type the site's own log text names, or null when it is unknown.
  ///
  /// The site title-cases its names and may use a curly apostrophe, so the
  /// comparison normalises both sides before it matches.
  static LogType? fromName(String name) {
    final wanted = _normalised(name);
    final renamed = _renamed[wanted];
    if (renamed != null) return all[renamed];
    for (final type in all.values) {
      if (_normalised(type.label) == wanted) return type;
    }
    return null;
  }

  /// Older names the site still carries in existing logs.
  static const _renamed = {
    'needs maintenance': 45,
    'owner attention requested': 45,
    'needs archived': 7,
    'reviewer attention requested': 7,
  };

  /// The grid's tiles: 7 folds into 45, so one tile carries both problems.
  static List<LogType> tiles(List<LogType> types) {
    final hasReport = types.any((type) => type.id == 45);
    return [
      for (final type in types)
        if (!(hasReport && type.id == 7)) type,
    ];
  }

  /// Logs only the cache owner can post, shown under their own label.
  static const ownerOnly = {5, 12, 22, 23, 24, 25, 46};

  static bool isOwnerOnly(int id) => ownerOnly.contains(id);

  static String _normalised(String name) =>
      name.trim().replaceAll('\u2019', "'").toLowerCase();

  /// The types the form may offer, in the site's order.
  ///
  /// [Update coordinates] is left out: the write body has no coordinate field.
  static List<LogType> selectable(Iterable<int> ids) => [
    for (final id in ids)
      if (id != 47 && all[id] != null) all[id]!,
  ];
}
