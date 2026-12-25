import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/theme/theme_store.dart';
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

  test('unknown, empty, and non-string values read as system', () async {
    for (final value in ['darkk', '', 7]) {
      SharedPreferences.setMockInitialValues({'theme.mode': value});
      expect(
        await const SharedPreferencesThemeStore().read(),
        ThemeMode.system,
        reason: '$value',
      );
    }
  });
}
