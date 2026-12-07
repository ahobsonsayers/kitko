import 'dart:convert';
import 'dart:typed_data';

/// A valid 1x1 transparent PNG, for widget tests that do not need a picture.
final Uint8List kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);
