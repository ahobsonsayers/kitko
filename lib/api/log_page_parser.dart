import 'dart:convert';

import 'log_models.dart';

/// Reads the site's log page.
///
/// The page is a Next.js document with the form's data embedded as JSON.
/// A missing or unreadable `logTypes` array means the page is not the form
/// (usually a sign-in page), so the caller must treat it as a failed fetch:
/// an empty list would look like "this cache cannot be logged".
LogFormInfo? parseLogFormInfo(String html) {
  final rawTypes = _jsonArrayAfter(html, 'logTypes');
  if (rawTypes == null) return null;
  final Object? decodedTypes;
  try {
    decodedTypes = jsonDecode(rawTypes);
  } on FormatException {
    return null;
  }
  if (decodedTypes is! List) return null;
  final types = <int>[];
  for (final entry in decodedTypes) {
    if (entry is Map && entry['value'] is num) {
      final id = (entry['value'] as num).toInt();
      if (id > 0) types.add(id);
    }
  }

  final count = RegExp(r'"totalTrackables"\s*:\s*"?(\d+)"?').firstMatch(html);
  final total = count == null ? 0 : int.tryParse(count.group(1)!) ?? 0;

  final trackables = <InventoryTrackable>[];
  final rawTrackables = _jsonArrayAfter(html, 'trackables');
  if (rawTrackables != null) {
    try {
      final decoded = jsonDecode(rawTrackables);
      if (decoded is List) {
        for (final entry in decoded) {
          if (entry is! Map) continue;
          final code = entry['referenceCode'];
          final name = entry['name'];
          if (code is String && name is String) {
            trackables.add(InventoryTrackable(referenceCode: code, name: name));
          }
        }
      }
    } on FormatException {
      // The inventory is optional; the log form still works without it.
    }
  }

  return LogFormInfo(
    logTypes: types,
    totalTrackables: total,
    trackables: trackables,
  );
}

/// The text of the JSON array that follows `"key":`, brackets included.
///
/// A bracket counter rather than a regex: a trackable name may itself contain
/// `]`, and a regex would cut the array short.
String? _jsonArrayAfter(String html, String key) {
  final marker = '"$key"';
  var at = html.indexOf(marker);
  if (at < 0) return null;
  at += marker.length;
  while (at < html.length && (html[at] == ' ' || html[at] == ':')) {
    at++;
  }
  if (at >= html.length || html[at] != '[') return null;
  final start = at;
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (; at < html.length; at++) {
    final char = html[at];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (char == r'\') {
        escaped = true;
      } else if (char == '"') {
        inString = false;
      }
      continue;
    }
    if (char == '"') {
      inString = true;
    } else if (char == '[') {
      depth++;
    } else if (char == ']') {
      depth--;
      if (depth == 0) return html.substring(start, at + 1);
    }
  }
  return null;
}
