import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/map/map_credit.dart';
import 'package:kitko/theme/app_theme.dart';

Future<void> pumpCredit(
  WidgetTester tester, {
  required Brightness appTheme,
  required Brightness mapBrightness,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildAppTheme(appTheme),
    home: Scaffold(
      body: Center(
        child: MapCredit(mapBrightness: mapBrightness, onTap: () {}),
      ),
    ),
  ),
);

Color? creditInk(WidgetTester tester) =>
    tester.widget<Icon>(find.byIcon(Icons.copyright)).color;

void main() {
  testWidgets('the map data dialog is compact', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => MapCredit(
                mapBrightness: Brightness.light,
                onTap: () => showMapCredit(context),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(MapCredit));
    await tester.pumpAndSettle();

    final card = tester.getRect(
      find.byWidgetPredicate(
        (widget) => widget is Material && widget.type == MaterialType.card,
      ),
    );
    final title = tester.getRect(find.text('Map data'));
    final body = tester.getRect(
      find.text('© OpenStreetMap contributors, under the ODbL'),
    );
    final close = tester.getRect(find.text('Close'));
    expect(card.width, lessThanOrEqualTo(320));
    expect(title.height, lessThanOrEqualTo(24));
    expect(
      tester
          .renderObject<RenderParagraph>(find.text('Map tiles by OpenFreeMap'))
          .text
          .style
          ?.fontSize,
      14,
    );
    expect(close.top - body.bottom, lessThanOrEqualTo(32));
  });
  testWidgets('a dark app theme keeps the light-map credit dark', (
    tester,
  ) async {
    await pumpCredit(
      tester,
      appTheme: Brightness.dark,
      mapBrightness: Brightness.light,
    );

    expect(
      creditInk(tester),
      buildAppTheme(Brightness.light).colorScheme.onSurface,
    );
  });
  testWidgets('a dark map flips the credit ink light', (tester) async {
    await pumpCredit(
      tester,
      appTheme: Brightness.light,
      mapBrightness: Brightness.dark,
    );

    expect(
      creditInk(tester),
      buildAppTheme(Brightness.dark).colorScheme.onSurface,
    );
  });
  testWidgets('a bare © credit with no pill behind it', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MapCredit(
              mapBrightness: Brightness.light,
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    );

    final mark = find.byIcon(Icons.copyright);
    expect(mark, findsOneWidget);
    expect(
      tester.widget<Icon>(mark).size,
      20,
      reason: 'the circular © mark is 20 dp',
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
