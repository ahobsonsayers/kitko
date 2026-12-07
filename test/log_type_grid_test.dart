import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/log/log_type.dart';
import 'package:geocache/log/log_type_grid.dart';

double _luminance(Color color) {
  double channel(double value) => value <= 0.03928
      ? value / 12.92
      : ((value + 0.055) / 1.055) *
            ((value + 0.055) / 1.055) *
            ((value + 0.055) / 1.055);
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

double _contrast(Color a, Color b) {
  final first = _luminance(a);
  final second = _luminance(b);
  final lighter = first > second ? first : second;
  final darker = first > second ? second : first;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  final types = LogType.selectable([2, 3, 4]);

  Widget host(ThemeData theme) => MaterialApp(
    theme: theme,
    home: Scaffold(
      body: LogTypeGrid(types: types, selected: 2, onSelected: (_) {}),
    ),
  );

  Color iconColorOf(WidgetTester tester, int typeId) {
    final icon = tester.widget<Icon>(
      find.descendant(
        of: find.byType(LogTypeGrid),
        matching: find.byIcon(LogType.of(typeId)!.icon),
      ),
    );
    return icon.color!;
  }

  testWidgets('the face glyphs hold 3:1 on the tile in either theme', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF388E3C),
        brightness: brightness,
      );
      await tester.pumpWidget(
        host(ThemeData(colorScheme: scheme, brightness: brightness)),
      );
      await tester.pumpAndSettle();

      // Found it is the selected tile; Didn't find it is unselected.
      for (final (id, background) in [
        (2, scheme.primaryContainer),
        (3, scheme.surfaceContainerLow),
      ]) {
        expect(
          _contrast(iconColorOf(tester, id), background),
          greaterThanOrEqualTo(3),
          reason: '$brightness type $id',
        );
      }
    }
  });
}
