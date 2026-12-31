import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/api/user_profile.dart';
import 'package:kitko/log/my_logs_screen.dart';

import 'support/fake_cache_logger.dart';

void main() {
  const cache = Cache(
    geocode: 'GC12345',
    name: 'SideTracked - New Malden',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 51.40502,
    lon: -0.25183,
  );

  const details = CacheDetails(geocode: 'GC12345', userToken: 'tkn-1');

  late FakeCacheLogger logger;
  var changes = 0;

  CacheLog log({
    String code = 'GL1',
    String type = 'Found it',
    String date = '05/03/2026',
    String text = 'TFTC',
    bool favorite = false,
    List<CacheImage> images = const [],
    List<String> imageGuids = const [],
  }) => CacheLog(
    type: type,
    author: 'TestCacher',
    date: date,
    text: text,
    code: code,
    favorite: favorite,
    images: images,
    imageGuids: imageGuids,
  );

  setUp(() {
    logger = FakeCacheLogger();
    changes = 0;
    logger.myLogs = [
      log(),
      log(code: 'GL2', type: 'Write note', date: '04/03/2026', text: 'A note'),
      log(code: 'GL3', date: '03/03/2026', text: 'Another find'),
    ];
  });

  Future<void> open(
    WidgetTester tester, {
    void Function(bool found, bool dnf)? onState,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          FlutterQuillLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: MyLogsScreen(
          cache: cache,
          details: details,
          logger: logger,
          onChanged: () => changes++,
          onState: onState,
          openUrl: (_) async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a session expiry on load returns to sign-in', (tester) async {
    logger.myLogsError = SessionExpiredException();
    var expired = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          FlutterQuillLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MyLogsScreen(
                    cache: cache,
                    details: details,
                    logger: logger,
                    onSessionExpired: () => expired = true,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(expired, isTrue);
    expect(find.byType(MyLogsScreen), findsNothing);
  });

  testWidgets('a session expiry without a callback shows the error and retry', (
    tester,
  ) async {
    logger.myLogsError = SessionExpiredException();
    await open(tester);

    expect(find.text('Loading your logs…'), findsNothing);
    expect(
      find.text('Your session has expired. Sign in again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('my logs are listed with their type, date and text', (
    tester,
  ) async {
    await open(tester);

    expect(find.byKey(const ValueKey('my-log-GL1')), findsOneWidget);
    expect(find.text('Found it'), findsNWidgets(2));
    expect(find.text('Write note'), findsOneWidget);
    expect(find.text('05/03/2026'), findsOneWidget);
    expect(find.textContaining('TFTC'), findsOneWidget);
  });

  testWidgets('a log row shows decoded html text', (tester) async {
    logger.myLogs = [log(text: '<p>Tom &amp; Jerry &lt;3</p>')];
    await open(tester);

    expect(find.textContaining('Tom & Jerry <3'), findsOneWidget);
  });

  testWidgets('a day-first device writes the date its own way', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'GB',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    logger.myLogs = [log(date: '11/20/2026')];
    await open(tester);

    expect(find.text('20/11/2026'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    expect(find.text('Found it on 20/11/2026'), findsOneWidget);
  });

  testWidgets('delete asks once and removes the row', (tester) async {
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    expect(find.text('Delete this log?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(logger.deleteCalls, 1);
    expect(logger.lastDeletedCode, 'GL1');
    expect(find.byKey(const ValueKey('my-log-GL1')), findsNothing);
    expect(changes, 1);
  });

  testWidgets('a delete in flight ignores a second confirm', (tester) async {
    logger.myLogs = [log()];
    logger.deleteGate = Completer<void>();
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextButton>(find.byKey(const ValueKey('edit-GL1')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.byKey(const ValueKey('delete-GL1')))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    if (tester.any(find.text('Delete this log?'))) {
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
    }

    logger.deleteGate!.complete();
    await tester.pumpAndSettle();

    expect(logger.deleteCalls, 1);
    expect(find.byKey(const ValueKey('my-log-GL1')), findsNothing);
  });

  testWidgets('cancelling the delete keeps the row', (tester) async {
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(logger.deleteCalls, 0);
    expect(find.byKey(const ValueKey('my-log-GL1')), findsOneWidget);
  });

  testWidgets('a delete failure keeps the row and shows the message', (
    tester,
  ) async {
    logger.deleteError = const LogPostException('You cannot delete this log.');
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('You cannot delete this log.'), findsOneWidget);
    expect(find.byKey(const ValueKey('my-log-GL1')), findsOneWidget);
  });

  testWidgets('a delete that times out but landed counts as done', (
    tester,
  ) async {
    logger.deleteError = TimeoutException('slow');
    logger.deleteRemovesOnError = true;
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('my-log-GL1')), findsNothing);
    expect(find.textContaining('did not say'), findsNothing);
  });

  for (final (name, entry, message) in [
    ('unreadable date', log(date: 'not a date'), 'cannot be read'),
    ('unreadable type', log(type: 'Something new'), 'type cannot be read'),
    (
      'Update coordinates',
      log(type: 'Update coordinates'),
      'edited on the site',
    ),
  ]) {
    testWidgets('a log with $name offers delete only', (tester) async {
      logger.myLogs = [entry];
      await open(tester);

      expect(find.textContaining(message), findsOneWidget);
      expect(find.byKey(const ValueKey('edit-GL1')), findsNothing);
      expect(find.byKey(const ValueKey('delete-GL1')), findsOneWidget);
    });
  }

  testWidgets('a busy cache reads the next page of my logs', (tester) async {
    logger.myLogs = [
      for (var index = 0; index < 26; index++)
        log(code: 'GL${index + 1}', text: 'Log $index'),
    ];
    await open(tester);

    expect(logger.myLogsCalls, 2);
    expect(find.byKey(const ValueKey('my-log-GL26')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('my-log-GL26')),
      200,
    );
    expect(find.byKey(const ValueKey('my-log-GL26')), findsOneWidget);
  });

  testWidgets('a US device writes the editor date its own way and posts noon', (
    tester,
  ) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'US',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    logger.myLogs = [log(date: 'Nov 5, 2026')];
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('edit-GL1')));
    await tester.pumpAndSettle();
    expect(find.text('11/05/2026'), findsOneWidget);

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(logger.lastUpdateDraft!.date, DateTime(2026, 11, 5, 12));
  });

  testWidgets(
    'a US account date parses on a GB device and edits the same day',
    (tester) async {
      tester.binding.platformDispatcher.localeTestValue = const Locale(
        'en',
        'GB',
      );
      addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
      logger.profileValue = const UserProfile(
        username: 'TestCacher',
        dateFormat: 'MM/dd/yyyy',
      );
      logger.myLogs = [log(date: '03/05/2026')];
      await open(tester);

      expect(find.text('05/03/2026'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('edit-GL1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(logger.lastUpdateDraft!.date, DateTime(2026, 3, 5, 12));
    },
  );

  testWidgets('Retry after a failed reload reports the new state', (
    tester,
  ) async {
    final states = <(bool, bool)>[];
    await open(tester, onState: (found, dnf) => states.add((found, dnf)));

    await tester.tap(find.byKey(const ValueKey('edit-GL1')));
    await tester.pumpAndSettle();
    logger.myLogsError = Exception('no');
    logger.myLogs = [log(type: 'Write note')];
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(states, isEmpty);

    logger.myLogsError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(states, [(false, false)]);
  });

  testWidgets('an empty list says so', (tester) async {
    logger.myLogs = const [];
    await open(tester);

    expect(find.textContaining('not logged this cache'), findsOneWidget);
  });

  testWidgets('editing from the list saves the same log', (tester) async {
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('edit-GL1')));
    await tester.pumpAndSettle();
    expect(find.text('Save changes'), findsOneWidget);

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.lastUpdateCode, 'GL1');
    expect(logger.lastUpdateDraft!.typeId, 2);
    expect(changes, 1);
  });

  testWidgets('editing a log with photos shows them and their details', (
    tester,
  ) async {
    logger.myLogs = [
      log(
        images: const [
          CacheImage(
            url: 'https://example.test/1.jpg',
            caption: 'The gate',
            guid: 'g1',
            description: 'By the path',
          ),
        ],
      ),
    ];
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('edit-GL1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('photo-0')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, 'The gate'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'By the path'), findsOneWidget);
  });

  testWidgets('editing keeps a guid-only photo id', (tester) async {
    logger.myLogs = [
      log(imageGuids: const ['img-only']),
    ];
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('edit-GL1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('photo-0')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-0')), findsOneWidget);

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.lastUpdateDraft!.imageGuids, ['img-only']);
  });

  Future<void> openFromHost(
    WidgetTester tester, {
    required void Function(bool found, bool dnf)? onState,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          FlutterQuillLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MyLogsScreen(
                      cache: cache,
                      details: details,
                      logger: logger,
                      onChanged: () => changes++,
                      onState: onState,
                      openUrl: (_) async => true,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a failed reload after an edit claims no state', (tester) async {
    final states = <(bool, bool)>[];
    await open(tester, onState: (found, dnf) => states.add((found, dnf)));

    await tester.tap(find.byKey(const ValueKey('edit-GL1')));
    await tester.pumpAndSettle();
    logger.myLogsError = Exception('no');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(states, isEmpty);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a successful edit reports the new state', (tester) async {
    final states = <(bool, bool)>[];
    await open(tester, onState: (found, dnf) => states.add((found, dnf)));

    await tester.tap(find.byKey(const ValueKey('edit-GL1')));
    await tester.pumpAndSettle();
    logger.myLogs = [log(type: 'Write note')];
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(states, [(false, false)]);
  });

  testWidgets('a delete after a failed reload claims no state', (tester) async {
    final states = <(bool, bool)>[];
    await open(tester, onState: (found, dnf) => states.add((found, dnf)));

    await tester.tap(find.byKey(const ValueKey('edit-GL1')));
    await tester.pumpAndSettle();
    logger.myLogsError = Exception('no');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('delete-GL2')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(logger.deleteCalls, 1);
    expect(states, isEmpty);
  });

  testWidgets('a delete that lands after I leave still updates the card', (
    tester,
  ) async {
    final states = <(bool, bool)>[];
    logger.myLogs = [log(), log(code: 'GL2', type: 'Write note')];
    logger.deleteGate = Completer<void>();
    await openFromHost(
      tester,
      onState: (found, dnf) => states.add((found, dnf)),
    );

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();

    Navigator.of(tester.element(find.byType(MyLogsScreen))).pop();
    await tester.pumpAndSettle();

    logger.deleteGate!.complete();
    await tester.pumpAndSettle();

    expect(changes, 1);
    expect(states, [(false, false)]);
  });

  testWidgets('a 5xx with a site message on a delete is re-read', (
    tester,
  ) async {
    logger.deleteError = const LogPostException(
      'Internal server error',
      statusCode: 500,
    );
    logger.deleteRemovesOnError = true;
    await open(tester);

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(changes, 1);
    expect(find.byKey(const ValueKey('my-log-GL1')), findsNothing);
    expect(find.text('Internal server error'), findsNothing);
  });

  testWidgets('a delete that times out after I leave is not reported as done', (
    tester,
  ) async {
    logger.deleteGate = Completer<void>();
    logger.deleteError = TimeoutException('slow');
    await openFromHost(tester, onState: (_, _) {});

    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();

    Navigator.of(tester.element(find.byType(MyLogsScreen))).pop();
    await tester.pumpAndSettle();

    logger.deleteGate!.complete();
    await tester.pumpAndSettle();

    expect(changes, 0);
  });

  testWidgets('a failed fetch shows Retry', (tester) async {
    logger.myLogsError = Exception('no');
    await open(tester);

    expect(find.text('Retry'), findsOneWidget);
  });
}
