import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Backing storage for [SessionStore], injectable for tests.
abstract class SecureStorageGateway {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// Production gateway over flutter_secure_storage.
class FlutterSecureStorageGateway implements SecureStorageGateway {
  FlutterSecureStorageGateway() : _storage = const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

/// Holds the geocaching.com website session cookies.
///
/// Domain filtering happens at capture time (cookies are queried per-URL);
/// this class only stores the name→value map.
class SessionStore {
  SessionStore(this._storage);

  static const _key = 'gc_session_cookies';
  static const _uaKey = 'gc_user_agent';

  /// A secure-storage read that never answers must not leave the app on a
  /// spinner: the wait is bounded and a timeout counts as "nothing stored".
  static const _readTimeout = Duration(seconds: 10);

  final SecureStorageGateway _storage;

  /// Whether a stored session counts as logged in.
  Future<bool> isLoggedIn() async => hasLoginMarker(await cookies());

  /// Logged in = presence of cookie `gspkauth` for geocaching.com
  /// Pure, so the capture gate
  /// is host-testable.
  static bool hasLoginMarker(Map<String, String> cookies) =>
      cookies.containsKey('gspkauth');

  Future<Map<String, String>> cookies() async {
    final raw = await _read(_key);
    if (raw == null || raw.isEmpty) return {};
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return {};
    }
    if (decoded is! Map<String, dynamic>) return {};
    return decoded.map((k, v) => MapEntry(k, v is String ? v : ''));
  }

  Future<void> save(Map<String, String> cookies) =>
      _storage.write(_key, jsonEncode(cookies));

  /// The WebView's own User-Agent, captured together with the cookies so the
  /// API presents the same identity the session was established with.
  Future<void> saveUserAgent(String userAgent) =>
      _storage.write(_uaKey, userAgent);

  Future<String?> userAgent() async {
    final value = await _read(_uaKey);
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> clear() async {
    await _storage.write(_key, '');
    await _storage.write(_uaKey, '');
  }

  /// A read that hangs (a stuck keystore) must not hang the app: past the
  /// timeout there is simply nothing stored.
  Future<String?> _read(String key) async {
    try {
      return await _storage.read(key).timeout(_readTimeout);
    } on TimeoutException {
      return null;
    }
  }
}
