import 'package:flutter/material.dart';

const _brandSeed = Color(0xFF388E3C);

ColorScheme appColorScheme(Brightness brightness) =>
    ColorScheme.fromSeed(seedColor: _brandSeed, brightness: brightness);

ThemeData buildAppTheme(Brightness brightness) {
  final scheme = appColorScheme(brightness);
  final theme = ThemeData(colorScheme: scheme);
  // Readable supporting text shares the body size; 12 sp is for labels only.
  final bodySmall = theme.textTheme.bodySmall?.copyWith(
    fontSize: 14,
    height: 20 / 14,
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(bodySmall: bodySmall),
  );
}
