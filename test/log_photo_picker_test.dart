import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/log/log_photo_picker.dart';

import 'support/tiny_png.dart';

void main() {
  test('a PNG pick becomes JPEG bytes the site accepts', () {
    final jpeg = jpegBytes(kTinyPng);

    expect(jpeg.sublist(0, 3), [0xFF, 0xD8, 0xFF]);
    expect(jpeg, isNot(equals(kTinyPng)));
  });

  test('JPEG bytes are left alone', () {
    final original = jpegBytes(kTinyPng);

    expect(identical(jpegBytes(original), original), isTrue);
  });

  test('undecodable bytes are rejected', () {
    expect(
      () => jpegBytes(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );
    expect(
      () => jpegBytes(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00])),
      throwsFormatException,
    );
  });
}
