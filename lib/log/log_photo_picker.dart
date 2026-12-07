import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

enum LogPhotoSource { camera, gallery }

/// The camera or gallery, behind a seam the widget tests can fake.
abstract interface class LogPhotoPicker {
  Future<Uint8List?> pick(LogPhotoSource source);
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
    return file?.readAsBytes();
  }
}
