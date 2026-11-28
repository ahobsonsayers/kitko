import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/map_credit.dart';

void main() {
  testWidgets('a lone © that reads as the credits button', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MapCredit(onTap: () => taps++)),
        ),
      ),
    );

    expect(find.text('©'), findsOneWidget);
    expect(find.bySemanticsLabel('Map data credits'), findsOneWidget);
    expect(tester.getSize(find.byType(MapCredit)), const Size(30, 30));

    await tester.tap(find.byType(MapCredit));
    expect(taps, 1);

    semantics.dispose();
  });
}
