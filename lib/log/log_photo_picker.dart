import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';

enum LogPhotoSource { camera, gallery }

/// The camera or gallery, behind a seam the widget tests can fake.
abstract interface class LogPhotoPicker {
  Future<Uint8List?> pick(LogPhotoSource source);
}

/// JPEG bytes, re-encoding anything else: the site accepts only JPEG.
Uint8List jpegBytes(Uint8List bytes) {
  final image.Image? decoded;
  try {
    decoded = image.decodeImage(bytes);
  } on Object {
    throw const FormatException('Could not read the photo');
  }
  if (decoded == null) throw const FormatException('Could not read the photo');
  final isJpeg =
      bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;
  if (isJpeg) return bytes;
  return image.encodeJpg(decoded, quality: 85);
}

class DeviceLogPhotoPicker implements LogPhotoPicker {
  const DeviceLogPhotoPicker();

  @override
  Future<Uint8List?> pick(LogPhotoSource source) async {
    final file = await ImagePicker().pickImage(
      source: source == LogPhotoSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 85,
    );
    final bytes = await file?.readAsBytes();
    return bytes == null ? null : jpegBytes(bytes);
  }
}
