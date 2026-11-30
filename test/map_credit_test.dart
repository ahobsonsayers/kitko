import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/map_credit.dart';

void main() {
  testWidgets('a © OSM pill that names the map source', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MapCredit(onTap: () => taps++)),
        ),
      ),
    );

    expect(find.text('© OSM'), findsOneWidget);
    expect(find.bySemanticsLabel('Map data credits'), findsOneWidget);
    final pill = tester.getSize(find.byKey(const ValueKey('map-credit')));
    expect(pill.height, 30);
    expect(pill.width, greaterThan(30));
    expect(
      tester.getRect(find.bySemanticsLabel('Map data credits')).height,
      greaterThanOrEqualTo(48),
      reason: 'the drawn pill is 30 dp; the touch target is 48',
    );

    await tester.tap(find.byType(MapCredit));
    expect(taps, 1);

    semantics.dispose();
  });
}
