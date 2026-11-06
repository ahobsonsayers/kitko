import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/auth/session_store.dart';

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
}
