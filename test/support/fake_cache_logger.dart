import 'dart:async';
import 'dart:typed_data';

import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/api/user_profile.dart';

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
  Object? updateError;
  Object? deleteError;
  Object? myLogsError;

  /// Models the site deleting the log even when the answer never arrives.
  bool deleteRemovesOnError = false;

  /// Holds a delete open so a test can leave the screen mid-flight.
  Completer<void>? deleteGate;

  List<CacheLog> myLogs = const [];
  String createdReference = 'GL123';
  String uploadedGuid = 'g1';
  Object? uploadError;
  int? failUploadOnCall;
  final Map<int, Object> uploadErrorsByCall = {};
  Completer<void>? uploadGate;
  Object? describeError;
  Object? deletePhotoError;

  int formCalls = 0;
  int profileCalls = 0;
  int favoriteCalls = 0;
  int inventoryCalls = 0;
  int createCalls = 0;
  int myLogsCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;
  String? lastUpdateCode;
  LogDraft? lastUpdateDraft;
  String? lastDeletedCode;
  int uploadCalls = 0;
  int describeCalls = 0;
  int deletePhotoCalls = 0;

  LogDraft? lastDraft;
  String? lastFormCode;
  Uint8List? lastPhoto;
  String? lastUploadedCode;
  String? describedName;
  String? describedDescription;
  String? deletedPhotoCode;
  String? deletedPhotoGuid;
  final calls = <String>[];

  @override
  Future<LogFormInfo> loadLogForm(String geocode, {String? logCode}) async {
    formCalls++;
    lastFormCode = logCode;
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
  Future<List<CacheLog>> fetchMyLogs(
    CacheDetails details, {
    int logPage = 1,
  }) async {
    myLogsCalls++;
    final error = myLogsError;
    if (error != null) throw error;
    return myLogs.skip((logPage - 1) * 25).take(25).toList();
  }

  @override
  Future<void> updateLog(String code, LogDraft draft) async {
    calls.add('update');
    updateCalls++;
    lastUpdateCode = code;
    lastUpdateDraft = draft;
    final error = updateError;
    if (error != null) throw error;
  }

  @override
  Future<void> deleteLog(String code) async {
    deleteCalls++;
    lastDeletedCode = code;
    if (deleteRemovesOnError) {
      myLogs = myLogs.where((log) => log.code != code).toList();
    }
    final gate = deleteGate;
    if (gate != null) await gate.future;
    final error = deleteError;
    if (error != null) throw error;
    myLogs = myLogs.where((log) => log.code != code).toList();
  }

  @override
  Future<String> uploadLogPhoto(
    String logReferenceCode,
    Uint8List bytes,
  ) async {
    calls.add('upload');
    uploadCalls++;
    lastUploadedCode = logReferenceCode;
    lastPhoto = bytes;
    final error = uploadErrorsByCall[uploadCalls] ?? uploadError;
    final at = failUploadOnCall;
    if (at != null && at == uploadCalls) throw error!;
    if (at == null && error != null) throw error;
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
    calls.add('describe');
    describeCalls++;
    describedName = name;
    describedDescription = description;
    final error = describeError;
    if (error != null) throw error;
  }

  @override
  Future<void> deleteLogPhoto(String logReferenceCode, String guid) async {
    calls.add('delete');
    deletePhotoCalls++;
    deletedPhotoCode = logReferenceCode;
    deletedPhotoGuid = guid;
    final error = deletePhotoError;
    if (error != null) throw error;
  }
}
