import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/map_mode_switch.dart';

void main() {
  Future<void> pumpSwitch(
    WidgetTester tester, {
    required bool list,
    ValueChanged<bool>? onChanged,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: MapModeSwitch(list: list, onChanged: onChanged ?? (_) {}),
        ),
      ),
    ),
  );

  testWidgets('the pill is 30 dp high inside 48 dp touch targets', (
    tester,
  ) async {
    await pumpSwitch(tester, list: false);
    expect(
      tester.getSize(find.byKey(const ValueKey('map-mode-pill'))).height,
      30,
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
