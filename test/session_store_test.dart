import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/auth/session_store.dart';

import 'support/in_memory_secure_storage.dart';

void main() {
  late InMemorySecureStorage storage;
  late SessionStore session;

  setUp(() {
    storage = InMemorySecureStorage();
    session = SessionStore(storage);
  });

  test('not logged in when empty', () async {
    expect(await session.isLoggedIn(), false);
  });

  test('write then read back round-trips cookies', () async {
    await session.save({'gspkauth': 'abc', 'other': 'x'});
    expect(await session.cookies(), {'gspkauth': 'abc', 'other': 'x'});
  });

  test('logged in once cookies saved', () async {
    await session.save({'gspkauth': 'abc'});
    expect(await session.isLoggedIn(), true);
  });

  test('stored cookies without the login marker are not logged in', () async {
    await session.save({'__RequestVerificationToken': 't'});
    expect(await session.isLoggedIn(), false);
  });

  test('an empty login cookie is not a session', () async {
    await session.save({'gspkauth': ''});
    expect(await session.isLoggedIn(), false);
  });

  test('capture gate rejects anonymous cookies without gspkauth', () {
    expect(
      SessionStore.hasLoginMarker({
        '__RequestVerificationToken': 't',
        '_ga': 'x',
      }),
      false,
    );
    expect(SessionStore.hasLoginMarker({'gspkauth': 'abc'}), true);
  });

  test('clear empties the session', () async {
    await session.save({'gspkauth': 'abc'});
    await session.clear();
    expect(await session.isLoggedIn(), false);
    expect(await session.cookies(), isEmpty);
  });

  test('overwrites previous cookies on save', () async {
    await session.save({'gspkauth': 'old'});
    await session.save({'gspkauth': 'new'});
    expect(await session.cookies(), {'gspkauth': 'new'});
  });

  test('corrupt stored cookies read back as empty, not a crash', () async {
    await storage.write('gc_session_cookies', '{not json');
    expect(await session.isLoggedIn(), false);
    expect(await session.cookies(), isEmpty);
  });

  test('user agent round-trips, empty when nothing captured', () async {
    expect(await session.userAgent(), isNull);
    await session.saveUserAgent('TestUA/1.0');
    expect(await session.userAgent(), 'TestUA/1.0');
  });

  test('clear empties the captured user agent too', () async {
    await session.saveUserAgent('TestUA/1.0');
    await session.clear();
    expect(await session.userAgent(), isNull);
  });

  test(
    'clear recovers from a first write failure and clears both keys',
    () async {
      final storage = _FailFirstWriteStorage();
      final store = SessionStore(storage);
      await store.save({'gspkauth': 'abc'});
      await store.saveUserAgent('TestUA/1.0');
      storage.failNext = true;

      await store.clear();

      expect(await store.isLoggedIn(), false);
      expect(await store.cookies(), isEmpty);
      expect(await store.userAgent(), isNull);
    },
  );

  test('clear retries a failed user agent clear too', () async {
    final storage = _FailKeyWriteOnceStorage('gc_user_agent');
    final store = SessionStore(storage);
    await store.save({'gspkauth': 'abc'});
    await store.saveUserAgent('TestUA/1.0');
    storage.failNext = true;

    await store.clear();

    expect(await store.isLoggedIn(), false);
    expect(await store.cookies(), isEmpty);
    expect(await store.userAgent(), isNull);
  });

  test('a write that never answers is bounded, not a hang', () async {
    // A stuck keystore must not wedge the caller: the login screen waits on
    // this write, and a hang there would leave the user with no way in.
    final store = SessionStore(
      NeverCompletingWriteStorage(),
      storageTimeout: const Duration(milliseconds: 50),
    );

    await expectLater(
      store.save({'gspkauth': 'abc'}),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('a write that fails is reported, not swallowed', () async {
    final store = SessionStore(RecordingSecureStorage()..failing = true);

    await expectLater(
      store.save({'gspkauth': 'abc'}),
      throwsA(isA<Exception>()),
    );
  });
}

class _FailFirstWriteStorage extends InMemorySecureStorage {
  bool failNext = false;

  @override
  Future<void> write(String key, String value) async {
    if (failNext) {
      failNext = false;
      throw Exception('write failed');
    }
    await super.write(key, value);
  }
}

class _FailKeyWriteOnceStorage extends InMemorySecureStorage {
  _FailKeyWriteOnceStorage(this.gatedKey);

  final String gatedKey;
  bool failNext = false;

  @override
  Future<void> write(String key, String value) async {
    if (key == gatedKey && failNext) {
      failNext = false;
      throw Exception('write failed');
    }
    await super.write(key, value);
  }
}
