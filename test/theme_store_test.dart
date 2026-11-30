import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/theme/theme_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('nothing stored reads as system', () async {
    expect(await const SharedPreferencesThemeStore().read(), ThemeMode.system);
  });

  test('each mode reads back from a new store instance', () async {
    for (final mode in ThemeMode.values) {
      await const SharedPreferencesThemeStore().save(mode);
      expect(await const SharedPreferencesThemeStore().read(), mode);
    }
  });

  test('a value it does not know reads as system', () async {
    SharedPreferences.setMockInitialValues({'theme.mode': 'darkk'});
    expect(await const SharedPreferencesThemeStore().read(), ThemeMode.system);
  });

  test('an empty value reads as system', () async {
    SharedPreferences.setMockInitialValues({'theme.mode': ''});
    expect(await const SharedPreferencesThemeStore().read(), ThemeMode.system);
  });

  test('a value stored as a number reads as system', () async {
    SharedPreferences.setMockInitialValues({'theme.mode': 7});
    expect(await const SharedPreferencesThemeStore().read(), ThemeMode.system);
  });
}
