import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/account/licences_screen.dart';

void main() {
  testWidgets('the page names OpenStreetMap and the licence', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LicencesScreen()));

    expect(find.widgetWithText(AppBar, 'Licences & copyright'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    expect(find.textContaining('ODbL'), findsOneWidget);
    expect(find.textContaining('OpenFreeMap'), findsOneWidget);
    expect(find.textContaining('OpenMapTiles'), findsOneWidget);
    expect(
      find.text('Flutter and every package the app is built on'),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Map data'),
        matching: find.byIcon(Icons.open_in_new),
      ),
      findsOneWidget,
      reason: 'the browser link says it leaves the app',
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Open source licences'),
        matching: find.byIcon(Icons.chevron_right),
      ),
      findsOneWidget,
      reason: 'an in-app page keeps the chevron, like the account rows',
    );
  });

  testWidgets('the open source row lists every package licence', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LicencesScreen()));

    await tester.tap(find.text('Open source licences'));
    await tester.pumpAndSettle();

    expect(find.byType(LicensePage), findsOneWidget);
    expect(
      tester.widget<LicensePage>(find.byType(LicensePage)).applicationName,
      'Kitko',
    );
  });
}
