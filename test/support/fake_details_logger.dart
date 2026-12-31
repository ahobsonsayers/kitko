import 'dart:async';
import 'dart:typed_data';

import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/api/user_profile.dart';

import 'fake_details_loader.dart';

/// A card loader that also reads my own logs, with a gate for races.
class FakeDetailsLogger extends FakeDetailsLoader implements CacheLogger {
  FakeDetailsLogger({
    super.page,
    super.logs,
    super.gallery,
    this.myLogs = const [],
  });

  List<CacheLog> myLogs;
  Completer<void>? myLogsGate;
  Object? myLogsError;

  @override
  Future<List<CacheLog>> fetchMyLogs(
    CacheDetails details, {
    int logPage = 1,
  }) async {
    final result = myLogs.skip((logPage - 1) * 25).take(25).toList();
    final gate = myLogsGate;
    if (gate != null) await gate.future;
    final error = myLogsError;
    if (error != null) throw error;
    return result;
  }

  @override
  Future<LogFormInfo> loadLogForm(String geocode, {String? logCode}) async =>
      const LogFormInfo(logTypes: [2]);

  @override
  Future<UserProfile> profile() async =>
      const UserProfile(username: 'TestCacher');

  @override
  Future<int?> loadFavoritePoints(String referenceCode) async => null;

  @override
  Future<List<InventoryTrackable>> loadTrackableInventory() async => const [];

  @override
  Future<String> createLog(LogDraft draft) async => 'GL1';

  @override
  Future<void> updateLog(String code, LogDraft draft) async {}

  @override
  Future<void> deleteLog(String code) async {}

  @override
  Future<String> uploadLogPhoto(
    String logReferenceCode,
    Uint8List bytes,
  ) async => 'g1';

  @override
  Future<void> describeLogPhoto(
    String logReferenceCode,
    String guid, {
    required String name,
    required String description,
  }) async {}

  @override
  Future<void> deleteLogPhoto(String logReferenceCode, String guid) async {}
}
