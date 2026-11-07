import 'dart:async';

import 'package:geocache/auth/session_store.dart';

/// Test fake for [SecureStorageGateway] with an in-memory map.
class InMemorySecureStorage implements SecureStorageGateway {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;
}

/// Test fake whose reads always fail, as a lost keystore key does after a
/// backup restore onto a new device.
class FailingSecureStorage implements SecureStorageGateway {
  @override
  Future<String?> read(String key) async => throw Exception('read failed');

  @override
  Future<void> write(String key, String value) async {}
}

/// Test fake whose reads never answer, as a stuck keystore does.
class NeverCompletingSecureStorage implements SecureStorageGateway {
  @override
  Future<String?> read(String key) => Completer<String?>().future;

  @override
  Future<void> write(String key, String value) async {}
}

/// Test fake whose writes never answer, as a stuck keystore does.
class NeverCompletingWriteStorage implements SecureStorageGateway {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) => Completer<void>().future;
}

/// Test fake that records the writes it receives. Set [failing] to make every
/// write fail, as a full or broken keystore does. Set [gate] to hold every
/// write open until it completes, as a slow keystore does.
class RecordingSecureStorage implements SecureStorageGateway {
  final Map<String, String> data = {};
  int writes = 0;
  bool failing = false;
  Completer<void>? gate;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    await gate?.future;
    if (failing) throw Exception('write failed');
    writes++;
    data[key] = value;
  }
}
