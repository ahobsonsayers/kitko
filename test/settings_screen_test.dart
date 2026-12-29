import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/account/licences_screen.dart';
import 'package:kitko/account/settings_screen.dart';

void main() {
  var loggedOut = false;
  ThemeMode? chosen;
  final picks = <ThemeMode>[];

  setUp(() {
    loggedOut = false;
    chosen = null;
    picks.clear();
  });

  Widget host() => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showSettings(
            context,
            onLogout: () => loggedOut = true,
            themeMode: ThemeMode.system,
            onThemeModeChanged: (mode) {
              chosen = mode;
              picks.add(mode);
            },
          ),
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
    expect(find.text('Map data and open source licences'), findsNothing);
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

  testWidgets('the theme row offers system, light and dark', (tester) async {
    await open(tester);

    expect(
      find.widgetWithText(ListTile, 'Theme'),
      findsOneWidget,
      reason: 'the row matches the other settings rows',
    );
    for (final label in ['System', 'Light', 'Dark']) {
      expect(
        find.widgetWithText(SegmentedButton<ThemeMode>, label),
        findsOneWidget,
      );
    }
    expect(
      tester
          .widget<SegmentedButton<ThemeMode>>(
            find.byType(SegmentedButton<ThemeMode>),
          )
          .selected,
      {ThemeMode.system},
      reason: 'the control shows the mode in force',
    );
  });

  testWidgets('picking dark reports the choice', (tester) async {
    await open(tester);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(chosen, ThemeMode.dark);
  });

  testWidgets('the control follows the choice and goes back to system', (
    tester,
  ) async {
    await open(tester);
    SegmentedButton<ThemeMode> control() =>
        tester.widget(find.byType(SegmentedButton<ThemeMode>));

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(control().selected, {ThemeMode.dark});

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();

    expect(control().selected, {ThemeMode.system});
    expect(picks, [ThemeMode.dark, ThemeMode.system]);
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
