import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/account/about_screen.dart';

void main() {
  testWidgets('the map credit names OpenStreetMap and the licence', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AboutScreen()));

    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    expect(find.textContaining('ODbL'), findsOneWidget);
  });

  testWidgets('the licences row opens the licence page', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AboutScreen()));

    await tester.tap(find.text('Licences'));
    await tester.pumpAndSettle();

    expect(find.byType(LicensePage), findsOneWidget);
  });
}
