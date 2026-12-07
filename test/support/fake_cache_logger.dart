import 'dart:async';
import 'dart:typed_data';

import 'package:geocache/api/cache_logger.dart';
import 'package:geocache/api/log_models.dart';
import 'package:geocache/api/user_profile.dart';

/// A logger the form tests drive directly: counts every call, returns what the
/// test sets, and throws what the test sets.
class FakeCacheLogger implements CacheLogger {
  FakeCacheLogger({LogFormInfo? form})
    : form = form ?? const LogFormInfo(logTypes: [2, 3, 4, 45]);

  LogFormInfo form;
  Object? formError;
  Completer<LogFormInfo>? formGate;

  UserProfile profileValue = const UserProfile(username: 'TestCacher');
  Object? profileError;

  int? favoritePoints;
  Object? favoriteError;

  List<InventoryTrackable> inventory = const [];
  Object? inventoryError;

  Object? createError;
  String createdReference = 'GL123';
  String uploadedGuid = 'g1';
  Object? uploadError;
  int? failUploadOnCall;
  Completer<void>? uploadGate;
  Object? describeError;

  int formCalls = 0;
  int profileCalls = 0;
  int favoriteCalls = 0;
  int inventoryCalls = 0;
  int createCalls = 0;
  int uploadCalls = 0;
  int describeCalls = 0;

  LogDraft? lastDraft;
  Uint8List? lastPhoto;
  String? describedName;
  String? describedDescription;

  @override
  Future<LogFormInfo> loadLogForm(String geocode) async {
    formCalls++;
    final gate = formGate;
    if (gate != null) return gate.future;
    final error = formError;
    if (error != null) throw error;
    return form;
  }

  @override
  Future<UserProfile> profile() async {
    profileCalls++;
    final error = profileError;
    if (error != null) throw error;
    return profileValue;
  }

  @override
  Future<int?> loadFavoritePoints(String referenceCode) async {
    favoriteCalls++;
    final error = favoriteError;
    if (error != null) throw error;
    return favoritePoints;
  }

  @override
  Future<List<InventoryTrackable>> loadTrackableInventory() async {
    inventoryCalls++;
    final error = inventoryError;
    if (error != null) throw error;
    return inventory;
  }

  @override
  Future<String> createLog(LogDraft draft) async {
    createCalls++;
    lastDraft = draft;
    final error = createError;
    if (error != null) throw error;
    return createdReference;
  }

  @override
  Future<String> uploadLogPhoto(
    String logReferenceCode,
    Uint8List bytes,
  ) async {
    uploadCalls++;
    lastPhoto = bytes;
    final at = failUploadOnCall;
    if (at != null && at == uploadCalls) throw uploadError!;
    if (at == null && uploadError != null) throw uploadError!;
    final gate = uploadGate;
    if (gate != null) await gate.future;
    return uploadedGuid;
  }

  @override
  Future<void> describeLogPhoto(
    String logReferenceCode,
    String guid, {
    required String name,
    required String description,
  }) async {
    describeCalls++;
    describedName = name;
    describedDescription = description;
    final error = describeError;
    if (error != null) throw error;
  }
}
