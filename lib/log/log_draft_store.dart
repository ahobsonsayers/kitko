import 'dart:convert';

import 'package:geocache/api/log_models.dart';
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
  });

  final int? typeId;
  final DateTime date;
  final String deltaJson;
  final bool favorite;
  final Map<String, TrackableActionKind> trackables;
}

abstract interface class LogDraftStore {
  Future<SavedLogDraft?> read(String geocode);
  Future<void> write(String geocode, SavedLogDraft draft);
  Future<void> clear(String geocode);
}

class SharedPreferencesLogDraftStore implements LogDraftStore {
  static String _key(String geocode) => 'logDraft.$geocode';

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
      return SavedLogDraft(
        typeId: typeId is num ? typeId.toInt() : null,
        date: date,
        deltaJson: delta,
        favorite: decoded['favorite'] == true,
        trackables: trackables,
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
      }),
    );
  }

  @override
  Future<void> clear(String geocode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(geocode));
  }
}
