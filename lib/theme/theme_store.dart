import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the user's theme choice lives between launches.
abstract interface class ThemeStore {
  Future<ThemeMode> read();
  Future<void> save(ThemeMode mode);
}

/// The choice in shared preferences.
///
/// Anything it cannot read — missing, unknown, or stored as another type —
/// means "follow the system", so a damaged store never leaves the app stuck.
class SharedPreferencesThemeStore implements ThemeStore {
  const SharedPreferencesThemeStore();

  static const _key = 'theme.mode';

  @override
  Future<ThemeMode> read() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      return switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    } on Object {
      return ThemeMode.system;
    }
  }

  @override
  Future<void> save(ThemeMode mode) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, mode.name);
    } on Object {
      // A failed save costs the choice next launch, not this session.
    }
  }
}
