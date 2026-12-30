import 'dart:convert';

import 'package:kitko/api/log_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A log the user typed but has not posted yet.
///
/// The editor is kept as Delta JSON so its formatting survives a restore.
/// Chosen photos are not saved: their bytes are not persisted.
class SavedLogDraft {
  const SavedLogDraft({
    this.typeId,
    required this.date,
    required this.deltaJson,
    this.favorite = false,
    this.trackables = const {},
    this.problem,
  });

  final int? typeId;
  final DateTime date;
  final String deltaJson;
  final bool favorite;
  final Map<String, TrackableActionKind> trackables;

  /// The problem reason picked in the form, or null when none was.
  final String? problem;
}

abstract interface class LogDraftStore {
  Future<SavedLogDraft?> read(String geocode);
  Future<void> write(String geocode, SavedLogDraft draft);
  Future<void> clear(String geocode);
}

class SharedPreferencesLogDraftStore implements LogDraftStore {
  static const _prefix = 'logDraft.';

  static String _key(String geocode) => '$_prefix$geocode';

  @override
  Future<SavedLogDraft?> read(String geocode) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(geocode));
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final date = DateTime.tryParse('${decoded['date']}');
      final delta = decoded['delta'];
      if (date == null || delta is! String) return null;
      final typeId = decoded['typeId'];
      final trackables = <String, TrackableActionKind>{};
      final rawTrackables = decoded['trackables'];
      if (rawTrackables is Map) {
        for (final entry in rawTrackables.entries) {
          final kind = TrackableActionKind.values.asNameMap()['${entry.value}'];
          if (kind != null) trackables['${entry.key}'] = kind;
        }
      }
      final problem = decoded['problem'];
      return SavedLogDraft(
        typeId: typeId is num ? typeId.toInt() : null,
        date: date,
        deltaJson: delta,
        favorite: decoded['favorite'] == true,
        trackables: trackables,
        problem: problem is String ? problem : null,
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String geocode, SavedLogDraft draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(geocode),
      jsonEncode({
        if (draft.typeId != null) 'typeId': draft.typeId,
        'date': draft.date.toIso8601String(),
        'delta': draft.deltaJson,
        'favorite': draft.favorite,
        'trackables': {
          for (final entry in draft.trackables.entries)
            entry.key: entry.value.name,
        },
        if (draft.problem != null) 'problem': draft.problem,
      }),
    );
  }

  @override
  Future<void> clear(String geocode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(geocode));
  }

  /// Removes every saved draft, so a new account cannot see an old one.
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where((key) => key.startsWith(_prefix))) {
      await prefs.remove(key);
    }
  }
}
