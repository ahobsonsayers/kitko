import 'dart:typed_data';

import 'log_models.dart';
import 'user_profile.dart';

/// The writes and reads the log form needs, apart from the whole client so
/// the form can be tested without a website session.
abstract interface class CacheLogger {
  /// The site's log page for [geocode]: its type list and the first inventory.
  Future<LogFormInfo> loadLogForm(String geocode);

  /// How many favourite points the account may still give, or null.
  Future<int?> loadFavoritePoints(String referenceCode);

  /// The full trackable inventory, when the log page embeds only the first 20.
  Future<List<InventoryTrackable>> loadTrackableInventory();

  Future<UserProfile> profile();

  /// Creates the log and returns its reference code, used by photo uploads.
  Future<String> createLog(LogDraft draft);

  /// Uploads one JPEG. Returns the image guid.
  Future<String> uploadLogPhoto(String logReferenceCode, Uint8List bytes);

  /// Saves a photo's name and description. Does nothing when both are empty.
  Future<void> describeLogPhoto(
    String logReferenceCode,
    String guid, {
    required String name,
    required String description,
  });
}
