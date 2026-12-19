import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/map_credit.dart';

void main() {
  testWidgets('a bare © credit with no pill behind it', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MapCredit(onTap: () => taps++)),
        ),
      ),
    );

    final glyph = find.text('©');
    expect(glyph, findsOneWidget);
    expect(
      tester.widget<Text>(glyph).style,
      Theme.of(tester.element(glyph)).textTheme.headlineSmall,
      reason: 'the glyph uses the Headline Small role',
    );
    expect(find.bySemanticsLabel('Map data credits'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MapCredit),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Material &&
              (widget.elevation > 0 ||
                  (widget.color != null && widget.color != Colors.transparent)),
        ),
      ),
      findsNothing,
      reason: 'the credit is a bare glyph, not a surface',
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('map-credit'))),
      const Size(48, 48),
    );
    expect(
      tester.getRect(find.bySemanticsLabel('Map data credits')).height,
      greaterThanOrEqualTo(48),
      reason: 'the glyph is small; the touch target is 48',
    );

    await tester.tap(find.byType(MapCredit));
    expect(taps, 1);

    semantics.dispose();
  });
}
