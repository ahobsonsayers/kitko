import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/map/map_filter_button.dart';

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

  testWidgets('the tap highlight stays inside the 40 dp surface', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MapFilterButton(onPressed: () {})),
      ),
    );
    final ink = tester.widget<InkWell>(
      find.byKey(const ValueKey('map-filter-button')),
    );
    final bounds = ink.customBorder!
        .getOuterPath(const Rect.fromLTWH(0, 0, 48, 48))
        .getBounds();
    expect(bounds, const Rect.fromLTRB(4, 4, 44, 44));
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

  testWidgets('a changed count pops the badge', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MapFilterButton(activeCount: 2, onPressed: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MapFilterButton(activeCount: 3, onPressed: () {}),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));

    final badge = find.byKey(const ValueKey('map-filter-badge'));
    expect(badge, findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('map-filter-surface')),
        matching: badge,
      ),
      findsNothing,
    );
    final transform = tester.widget<Transform>(badge);
    expect(transform.transform.getColumn(0).length, lessThan(1));

    await tester.pumpAndSettle();
    expect(
      tester.widget<Transform>(badge).transform.getColumn(0).length,
      closeTo(1, 0.001),
    );
  });

  testWidgets('the filter surface colour animates on a count change', (
    tester,
  ) async {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF388E3C));
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MapFilterButton(activeCount: count, onPressed: () {}),
                  TextButton(
                    onPressed: () => setState(() => count = 2),
                    child: const Text('bump'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('bump'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    final mid = tester
        .widget<Material>(find.byKey(const ValueKey('map-filter-surface')))
        .color;
    expect(mid, isNot(scheme.surface));
    expect(mid, isNot(scheme.surfaceContainerHighest));

    await tester.pumpAndSettle();
    final end = tester
        .widget<Material>(find.byKey(const ValueKey('map-filter-surface')))
        .color;
    expect(end, scheme.surfaceContainerHighest);
  });

  testWidgets('filter animation durations stop when animations are off', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: MapFilterButton(activeCount: 2, onPressed: () {}),
            ),
          ),
        ),
      ),
    );

    final colour = tester.widget<TweenAnimationBuilder<Color?>>(
      find.byKey(const ValueKey('map-filter-colour')),
    );
    expect(colour.duration, Duration.zero);
    final transform = tester.widget<Transform>(
      find.byKey(const ValueKey('map-filter-badge')),
    );
    expect(transform.transform.getColumn(0).length, closeTo(1, 0.001));
  });
}
