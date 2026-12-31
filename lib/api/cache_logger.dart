import 'dart:typed_data';

import 'cache_details.dart';
import 'log_models.dart';
import 'user_profile.dart';

/// The writes and reads the log form needs, apart from the whole client so
/// the form can be tested without a website session.
abstract interface class CacheLogger {
  /// The site's log page for [geocode]: its type list and the first inventory.
  /// An edit reads [logCode]'s own edit page, as c:geo does.
  Future<LogFormInfo> loadLogForm(String geocode, {String? logCode});

  /// How many favourite points the account may still give, or null.
  Future<int?> loadFavoritePoints(String referenceCode);

  /// The full trackable inventory, when the log page embeds only the first 20.
  Future<List<InventoryTrackable>> loadTrackableInventory();

  Future<UserProfile> profile();

  /// Creates the log and returns its reference code, used by photo uploads.
  Future<String> createLog(LogDraft draft);

  /// My own logs on [details]'s cache, newest first, 25 per page.
  Future<List<CacheLog>> fetchMyLogs(CacheDetails details, {int logPage = 1});

  /// Rewrites my log [code] with [draft]'s type, date, text and favourite.
  Future<void> updateLog(String code, LogDraft draft);

  /// Deletes my log [code] with the site's own reason text.
  Future<void> deleteLog(String code);

  /// Uploads one JPEG. Returns the image guid.
  Future<String> uploadLogPhoto(String logReferenceCode, Uint8List bytes);

  /// Saves a photo's name and description. Does nothing when both are empty.
  Future<void> describeLogPhoto(
    String logReferenceCode,
    String guid, {
    required String name,
    required String description,
  });

  /// Deletes one of the log's photos by its guid.
  Future<void> deleteLogPhoto(String logReferenceCode, String guid);
}

/// The account's site date format, or null when the profile cannot be read.
Future<String?> siteDateFormatOf(CacheLogger logger) async {
  try {
    return (await logger.profile()).dateFormat;
  } on Object {
    return null;
  }
}
