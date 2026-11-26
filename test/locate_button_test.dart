import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/locate_button.dart';

void main() {
  Future<void> pumpButton(
    WidgetTester tester, {
    required VoidCallback onPressed,
    bool busy = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: LocateButton(onPressed: onPressed, busy: busy),
          ),
        ),
      ),
    );
  }

  testWidgets('it is a 48 dp button that says what it does', (tester) async {
    await pumpButton(tester, onPressed: () {});

    expect(
      tester.getSize(find.byKey(const ValueKey('map-locate'))),
      const Size.square(48),
    );
    expect(find.byTooltip('Centre on my location'), findsOneWidget);
  });

  testWidgets('a tap centres on the user', (tester) async {
    var taps = 0;
    await pumpButton(tester, onPressed: () => taps++);

    await tester.tap(find.byKey(const ValueKey('map-locate')));

    expect(taps, 1);
  });

  testWidgets('while busy it spins and ignores taps', (tester) async {
    var taps = 0;
    await pumpButton(tester, onPressed: () => taps++, busy: true);

    expect(find.byKey(const ValueKey('locate-busy')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('map-locate')));
    expect(taps, 0);
  });
}
