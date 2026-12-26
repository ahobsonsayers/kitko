import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const int maxSearchHistory = 10;

/// Search terms remembered on this device, newest first.
abstract interface class SearchHistoryStore {
  Future<List<String>> read();
  Future<void> save(List<String> terms);
  Future<void> clear();
}

/// The history in shared preferences, under one key.
class SharedPreferencesSearchHistoryStore implements SearchHistoryStore {
  static const _key = 'search.history';

  @override
  Future<List<String>> read() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final terms = <String>[];
      for (final item in decoded) {
        if (item is! String) continue;
        final term = item.trim();
        if (term.isEmpty) continue;
        if (terms.any((t) => t.toLowerCase() == term.toLowerCase())) continue;
        terms.add(term);
        if (terms.length >= maxSearchHistory) break;
      }
      return terms;
    } on Object {
      // Unreadable storage is no history, not a search failure.
      return const [];
    }
  }

  @override
  Future<void> save(List<String> terms) async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode(terms),
      );
    } on Object {
      // A failed save must not break search.
    }
  }

  @override
  Future<void> clear() async {
    try {
      await (await SharedPreferences.getInstance()).remove(_key);
    } on Object {
      // Same for a failed clear.
    }
  }
}

/// Puts [term] first, trimmed, dropping an older match ignoring case.
List<String> rememberSearchTerm(List<String> terms, String term) {
  final trimmed = term.trim();
  if (trimmed.isEmpty) return terms;
  final lower = trimmed.toLowerCase();
  return [
    trimmed,
    ...terms.where((existing) => existing.toLowerCase() != lower),
  ].take(maxSearchHistory).toList();
}

/// Stored terms containing [query] ignoring case, in stored order.
List<String> suggestSearchTerms(List<String> terms, String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return const [];
  final lower = trimmed.toLowerCase();
  return terms.where((term) {
    final lowerTerm = term.toLowerCase();
    return lowerTerm != lower && lowerTerm.contains(lower);
  }).toList();
}
