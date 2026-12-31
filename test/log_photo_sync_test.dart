import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/log/log_edit_target.dart';
import 'package:kitko/log/log_photo_sync.dart';

import 'support/fake_cache_logger.dart';

void main() {
  late FakeCacheLogger logger;

  setUp(() {
    logger = FakeCacheLogger();
  });

  Future<LogPhotoSyncResult> runSync({
    List<LogDraftPhoto> photos = const [],
    List<LogEditPhoto> originalPhotos = const [],
    Set<String>? deletedGuids,
    void Function(LogDraftPhoto?)? onUploading,
  }) => syncLogPhotos(
    logger: logger,
    reference: 'GL123',
    photos: photos,
    originalPhotos: originalPhotos,
    deletedGuids: deletedGuids ?? <String>{},
    onUploading: onUploading ?? (_) {},
  );

  test(
    'upload, describe and delete run in order and update photo state',
    () async {
      final photo = LogDraftPhoto(Uint8List.fromList([1, 2, 3]));
      final deletedGuids = <String>{};
      final uploading = <LogDraftPhoto?>[];

      final result = await runSync(
        photos: [photo],
        originalPhotos: const [
          LogEditPhoto(guid: 'gone', url: 'https://example.com/gone.jpg'),
        ],
        deletedGuids: deletedGuids,
        onUploading: uploading.add,
      );

      expect(logger.calls, ['upload', 'describe', 'delete']);
      expect(photo.guid, 'g1');
      expect(photo.uploaded, isTrue);
      expect(photo.originalName, 'Image');
      expect(photo.originalDescription, '');
      expect(deletedGuids, {'gone'});
      expect(uploading, [photo, null]);
      expect(result.failedPhotos, 0);
      expect(result.failedCaptions, 0);
      expect(result.failedDeletes, 0);
      expect(result.uncertainPhotos, 0);
      expect(result.sessionExpired, isFalse);
    },
  );

  test(
    'an upload timeout marks the photo uncertain and is not retried',
    () async {
      logger.uploadError = TimeoutException('no answer');
      final photo = LogDraftPhoto(Uint8List.fromList([1]));

      final first = await runSync(photos: [photo]);

      expect(first.uncertainPhotos, 1);
      expect(photo.uncertain, isTrue);
      expect(photo.uploaded, isFalse);

      logger.uploadError = null;
      final second = await runSync(photos: [photo]);

      expect(second.uncertainPhotos, 1);
      expect(logger.uploadCalls, 1);
      expect(photo.uploaded, isFalse);
    },
  );

  test('a caption failure is counted and stops caption work', () async {
    logger.describeError = Exception('no');
    final first = LogDraftPhoto.existing(
      guid: 'g1',
      url: 'https://example.com/1.jpg',
      name: 'Old one',
    )..name = 'New one';
    final second = LogDraftPhoto.existing(
      guid: 'g2',
      url: 'https://example.com/2.jpg',
      name: 'Old two',
    )..name = 'New two';

    final result = await runSync(
      photos: [first, second],
      originalPhotos: const [
        LogEditPhoto(guid: 'gone', url: 'https://example.com/gone.jpg'),
      ],
    );

    expect(result.failedCaptions, 1);
    expect(result.failedDeletes, 0);
    expect(logger.describeCalls, 1);
    expect(logger.deletePhotoCalls, 0);
  });

  test(
    'a removed original photo is deleted once and kept in the set',
    () async {
      const originalPhotos = [
        LogEditPhoto(guid: 'gone', url: 'https://example.com/gone.jpg'),
      ];
      final deletedGuids = <String>{};

      await runSync(originalPhotos: originalPhotos, deletedGuids: deletedGuids);
      await runSync(originalPhotos: originalPhotos, deletedGuids: deletedGuids);

      expect(logger.deletePhotoCalls, 1);
      expect(deletedGuids, {'gone'});
    },
  );

  test('session expiry during upload stops and reports expiry', () async {
    logger.uploadError = SessionExpiredException();
    final photo = LogDraftPhoto(Uint8List.fromList([1]));

    final result = await runSync(
      photos: [photo],
      originalPhotos: const [
        LogEditPhoto(guid: 'gone', url: 'https://example.com/gone.jpg'),
      ],
    );

    expect(result.sessionExpired, isTrue);
    expect(result.failedPhotos, 0);
    expect(photo.uploaded, isFalse);
    expect(logger.uploadCalls, 1);
    expect(logger.describeCalls, 0);
    expect(logger.deletePhotoCalls, 0);
  });
}
