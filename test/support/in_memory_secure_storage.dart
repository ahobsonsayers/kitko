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
