import 'dart:convert';

import 'package:kitko/api/log_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A log the user typed but has not posted yet.
///
/// The editor's Markdown keeps words and formatting across a restore.
/// Chosen photos are not saved: their bytes are not persisted.
class SavedLogDraft {
  const SavedLogDraft({
    this.typeId,
    required this.date,
    required this.markdown,
    this.favorite = false,
    this.trackables = const {},
    this.problem,
  });

  final int? typeId;
  final DateTime date;
  final String markdown;
  final bool favorite;
  final Map<String, TrackableActionKind> trackables;

  /// The problem reason picked in the form, or null when none was.
  final String? problem;
}

abstract interface class LogDraftStore {
  Future<SavedLogDraft?> read(String geocode, {String? account});
  Future<void> write(String geocode, SavedLogDraft draft, {String? account});
  Future<void> clear(String geocode, {String? account});
  Future<void> clearAll();
}

class SharedPreferencesLogDraftStore implements LogDraftStore {
  static const _prefix = 'logDraft.';

  static String _key(String geocode) => '$_prefix$geocode';

  @override
  Future<SavedLogDraft?> read(String geocode, {String? account}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(geocode));
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final storedAccount = decoded['account'];
      if (storedAccount is String) {
        if (storedAccount != account) return null;
      } else if (account != null) {
        return null;
      }
      final date = DateTime.tryParse('${decoded['date']}');
      final rawMarkdown = decoded['markdown'];
      final markdown = rawMarkdown is String
          ? rawMarkdown
          : _legacyMarkdown(decoded['delta']);
      if (date == null || markdown == null) return null;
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
        markdown: markdown,
        favorite: decoded['favorite'] == true,
        trackables: trackables,
        problem: problem is String ? problem : null,
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(
    String geocode,
    SavedLogDraft draft, {
    String? account,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(geocode),
      jsonEncode({
        'account': ?account,
        if (draft.typeId != null) 'typeId': draft.typeId,
        'date': draft.date.toIso8601String(),
        'markdown': draft.markdown,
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
  Future<void> clear(String geocode, {String? account}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(geocode));
  }

  /// Reads a draft saved by the old rich-text editor as plain text.
  static String? _legacyMarkdown(Object? deltaJson) {
    if (deltaJson is! String) return null;
    try {
      final ops = jsonDecode(deltaJson);
      if (ops is! List) return null;
      final text = StringBuffer();
      for (final op in ops) {
        if (op is Map && op['insert'] is String) {
          text.write(op['insert'] as String);
        }
      }
      return text.toString();
    } on Object {
      return null;
    }
  }

  /// Removes every saved draft, so a new account cannot see an old one.
  @override
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where((key) => key.startsWith(_prefix))) {
      await prefs.remove(key);
    }
  }
}

/// The account that owns the saved drafts.
Future<String?> readDraftAccount() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString('logDraft.account');
}

/// Records the account that owns the saved drafts.
Future<void> writeDraftAccount(String account) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('logDraft.account', account);
}
