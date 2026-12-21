import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/map_filter_button.dart';

void main() {
  testWidgets('filter button is 48 dp with a 40 dp visual and reports taps', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MapFilterButton(onPressed: () => taps++)),
        ),
      ),
    );

    final button = find.byKey(const ValueKey('map-filter-button'));
    expect(tester.getSize(button), const Size(48, 48));
    expect(
      tester.getSize(find.byKey(const ValueKey('map-filter-surface'))),
      const Size(40, 40),
    );
    expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);

    await tester.tap(button);
    expect(taps, 1);
  });

  testWidgets('an active filter shows its count and selected surface', (
    tester,
  ) async {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF388E3C));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: Scaffold(
          body: Center(
            child: MapFilterButton(activeCount: 2, onPressed: () {}),
          ),
        ),
      ),
    );

    final surface = tester.widget<Material>(
      find.byKey(const ValueKey('map-filter-surface')),
    );
    expect(surface.color, scheme.surfaceContainerHighest);
    expect(find.text('2'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Filter caches')),
      isSemantics(
        label: 'Filter caches',
        value: '2 active',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
