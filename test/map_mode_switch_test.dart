import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/map/map_mode_switch.dart';

void main() {
  Future<void> pumpSwitch(
    WidgetTester tester, {
    required bool list,
    ValueChanged<bool>? onChanged,
    TextScaler textScaler = TextScaler.noScaling,
  }) => tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: MapModeSwitch(list: list, onChanged: onChanged ?? (_) {}),
        ),
      ),
    ),
  );

  testWidgets('the pill is 36 dp high inside 48 dp touch targets', (
    tester,
  ) async {
    await pumpSwitch(tester, list: false);
    expect(
      tester.getSize(find.byKey(const ValueKey('map-mode-pill'))).height,
      36,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('map-view-button'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('list-view-button'))).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('the labels are 16 sp and fit the pill at 1.3x', (tester) async {
    await pumpSwitch(
      tester,
      list: false,
      textScaler: const TextScaler.linear(1.3),
    );

    for (final label in ['Map', 'List']) {
      final style = tester
          .renderObject<RenderParagraph>(find.text(label))
          .text
          .style;
      expect(style?.fontSize, 16);
    }
    final pill = tester.getRect(find.byKey(const ValueKey('map-mode-pill')));
    final label = tester.getRect(find.text('Map'));
    expect(pill.height, greaterThan(36));
    expect(label.height, lessThanOrEqualTo(pill.height));
  });

  testWidgets('the selected highlight fills its segment width', (tester) async {
    await pumpSwitch(tester, list: false);
    final selected = find.descendant(
      of: find.byKey(const ValueKey('map-view-button')),
      matching: find.byType(AnimatedContainer),
    );
    expect(tester.getSize(selected).width, 64);
    await tester.pumpAndSettle();
    expect(tester.getSize(selected).width, 64);
  });

  testWidgets('the tap highlight stays inside the pill', (tester) async {
    await pumpSwitch(tester, list: false);
    final ink = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const ValueKey('map-view-button')),
        matching: find.byType(InkWell),
      ),
    );
    final bounds = ink.customBorder!
        .getOuterPath(const Rect.fromLTWH(0, 0, 64, 48))
        .getBounds();
    expect(bounds, const Rect.fromLTRB(0, 6, 64, 42));
  });

  testWidgets('a tap reports the chosen view', (tester) async {
    bool? changed;
    await pumpSwitch(
      tester,
      list: false,
      onChanged: (value) => changed = value,
    );
    await tester.tap(find.byKey(const ValueKey('list-view-button')));
    expect(changed, isTrue);
  });

  testWidgets('the current view is marked selected for semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpSwitch(tester, list: true);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('list-view-button'))),
      isSemantics(
        isButton: true,
        isSelected: true,
        label: 'List',
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('map-view-button'))),
      isSemantics(
        isButton: true,
        isSelected: false,
        label: 'Map',
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
