import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/account/licences_screen.dart';
import 'package:geocache/account/settings_screen.dart';

void main() {
  var loggedOut = false;

  setUp(() => loggedOut = false);

  Widget host() => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () =>
              showSettings(context, onLogout: () => loggedOut = true),
          child: const Text('open settings'),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('open settings'));
    await tester.pumpAndSettle();
  }

  testWidgets('log out is the first row, above the licences row', (
    tester,
  ) async {
    await open(tester);

    final logout = tester.getCenter(find.widgetWithText(ListTile, 'Log out'));
    final licences = tester.getCenter(
      find.widgetWithText(ListTile, 'Licences & copyright'),
    );

    expect(logout.dy, lessThan(licences.dy));
  });

  testWidgets('the rows are grouped under Account and App', (tester) async {
    await open(tester);

    final account = tester.getRect(find.text('Account'));
    final logout = tester.getRect(find.widgetWithText(ListTile, 'Log out'));
    final app = tester.getRect(find.text('App'));
    final licences = tester.getRect(
      find.widgetWithText(ListTile, 'Licences & copyright'),
    );

    expect(account.top, lessThan(logout.top));
    expect(app.top, greaterThan(logout.bottom));
    expect(app.top, lessThan(licences.top));
  });

  testWidgets('cancel keeps settings open', (tester) async {
    await open(tester);

    await tester.tap(find.widgetWithText(ListTile, 'Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(loggedOut, isFalse);
  });

  testWidgets('log out leaves settings before it reports back', (tester) async {
    await open(tester);

    await tester.tap(find.widgetWithText(ListTile, 'Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(loggedOut, isTrue);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.text('open settings'), findsOneWidget);
  });

  testWidgets('the licences row opens the licences page', (tester) async {
    await open(tester);

    await tester.tap(find.widgetWithText(ListTile, 'Licences & copyright'));
    await tester.pumpAndSettle();

    expect(find.byType(LicencesScreen), findsOneWidget);
  });
}
