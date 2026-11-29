import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/account/licences_screen.dart';

void main() {
  testWidgets('the page names OpenStreetMap and the licence', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LicencesScreen()));

    expect(find.widgetWithText(AppBar, 'Licences & copyright'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    expect(find.textContaining('ODbL'), findsOneWidget);
  });

  testWidgets('the open source row lists every package licence', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LicencesScreen()));

    await tester.tap(find.text('Open source licences'));
    await tester.pumpAndSettle();

    expect(find.byType(LicensePage), findsOneWidget);
  });
}
