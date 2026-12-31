import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/log/log_edit_target.dart';

class LogDraftPhoto {
  LogDraftPhoto(Uint8List this.bytes)
    : url = null,
      name = '',
      description = '',
      originalName = '',
      originalDescription = '',
      uploaded = false;

  LogDraftPhoto.existing({
    required this.guid,
    required this.url,
    this.name = '',
    this.description = '',
  }) : bytes = null,
       originalName = name,
       originalDescription = description,
       uploaded = true;

  final Uint8List? bytes;
  final String? url;
  String name;
  String description;
  String originalName;
  String originalDescription;
  String? guid;
  bool uploaded;
  bool uncertain = false;
}

class LogPhotoSyncResult {
  const LogPhotoSyncResult({
    this.failedPhotos = 0,
    this.failedCaptions = 0,
    this.failedDeletes = 0,
    this.uncertainPhotos = 0,
    this.sessionExpired = false,
  });

  final int failedPhotos;
  final int failedCaptions;
  final int failedDeletes;
  final int uncertainPhotos;
  final bool sessionExpired;
}

/// The title c:geo gives a photo: its name, or its default numbered title.
String photoTitleFor(int index, List<LogDraftPhoto> photos) {
  final name = photos[index].name;
  if (name.trim().isNotEmpty) return name;
  return photos.length <= 1 ? 'Image' : 'Image ${index + 1}';
}

/// Uploads new photos, saves changed captions, then deletes removed photos,
/// in the same order c:geo uses after a log create or edit.
Future<LogPhotoSyncResult> syncLogPhotos({
  required CacheLogger logger,
  required String reference,
  required List<LogDraftPhoto> photos,
  required List<LogEditPhoto> originalPhotos,
  required Set<String> deletedGuids,
  required void Function(LogDraftPhoto?) onUploading,
}) async {
  var failed = 0;
  var captions = 0;
  var deletes = 0;
  var uncertain = 0;
  try {
    for (final (index, photo) in photos.indexed) {
      if (!photo.uploaded) {
        if (photo.uncertain) {
          uncertain++;
          continue;
        }
        onUploading(photo);
        try {
          photo.guid = await logger.uploadLogPhoto(reference, photo.bytes!);
          photo.uploaded = true;
        } on SessionExpiredException {
          return const LogPhotoSyncResult(sessionExpired: true);
        } on TimeoutException {
          photo.uncertain = true;
          uncertain++;
          continue;
        } on http.ClientException {
          photo.uncertain = true;
          uncertain++;
          continue;
        } on Object {
          failed++;
          break;
        }
      }
      final guid = photo.guid;
      if (guid == null) continue;
      final title = photoTitleFor(index, photos);
      final needsDescribe =
          title != photo.originalName ||
          photo.description != photo.originalDescription;
      if (!needsDescribe) continue;
      try {
        await logger.describeLogPhoto(
          reference,
          guid,
          name: title,
          description: photo.description,
        );
        photo.originalName = title;
        photo.originalDescription = photo.description;
      } on SessionExpiredException {
        return const LogPhotoSyncResult(sessionExpired: true);
      } on Object {
        captions++;
        break;
      }
    }

    if (failed == 0 && captions == 0 && uncertain == 0) {
      for (final photo in originalPhotos) {
        final kept = photos.any((current) => current.guid == photo.guid);
        if (kept || deletedGuids.contains(photo.guid)) continue;
        try {
          await logger.deleteLogPhoto(reference, photo.guid);
          deletedGuids.add(photo.guid);
        } on SessionExpiredException {
          return const LogPhotoSyncResult(sessionExpired: true);
        } on Object {
          deletes++;
          break;
        }
      }
    }

    return LogPhotoSyncResult(
      failedPhotos: failed,
      failedCaptions: captions,
      failedDeletes: deletes,
      uncertainPhotos: uncertain,
    );
  } finally {
    onUploading(null);
  }
}
