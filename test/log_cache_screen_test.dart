import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/api/user_profile.dart';
import 'package:kitko/format/date.dart';
import 'package:kitko/log/log_cache_screen.dart';
import 'package:kitko/log/log_draft_store.dart';
import 'package:kitko/log/log_edit_target.dart';
import 'package:kitko/log/log_editor.dart';
import 'package:kitko/log/log_photo_picker.dart';
import 'package:kitko/log/log_type_grid.dart';
import 'package:kitko/theme/motion.dart';
import 'package:kitko/widgets/error_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_cache_logger.dart';
import 'support/tiny_png.dart';

void main() {
  const cache = Cache(
    geocode: 'GC12345',
    name: 'SideTracked - New Malden',
    typeId: 2,
    typeName: 'Traditional Cache',
    lat: 51.40502,
    lon: -0.25183,
  );

  late FakeCacheLogger logger;
  late _FakePicker picker;
  late _MemoryDraftStore store;
  int? result;
  var sessionExpired = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    logger = FakeCacheLogger();
    picker = _FakePicker(kTinyPng);
    store = _MemoryDraftStore();
    result = null;
    sessionExpired = false;
  });

  Future<void> open(
    WidgetTester tester, {
    bool settle = true,
    LogEditTarget? editing,
    CacheDetails? details,
    String? siteDateFormat,
    NavigatorObserver? observer,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [?observer],
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF388E3C)),
        ),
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
                onPressed: () async {
                  result = await Navigator.of(context).push<int>(
                    MaterialPageRoute(
                      builder: (_) => LogCacheScreen(
                        cache: cache,
                        logger: logger,
                        picker: picker,
                        draftStore: store,
                        editing: editing,
                        details: details,
                        siteDateFormat: siteDateFormat,
                        onSessionExpired: () => sessionExpired = true,
                        openUrl: (_) async => true,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  void seedOfflineDraft() {
    logger.formError = ClientException('offline');
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 45,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'offline words',
        problem: 'logWet',
      ),
    );
  }

  void premium({int points = 3}) {
    logger.profileValue = const UserProfile(
      username: 'TestCacher',
      referenceCode: 'PR1',
      isPremium: true,
    );
    logger.favoritePoints = points;
  }

  void type(WidgetTester tester, String text) {
    final editor = tester.widget<LogEditor>(find.byType(LogEditor));
    editor.controller.replaceText(
      0,
      0,
      text,
      TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Finder tile(String label) =>
      find.descendant(of: find.byType(LogTypeGrid), matching: find.text(label));

  void setText(WidgetTester tester, String text) {
    final editor = tester.widget<LogEditor>(find.byType(LogEditor));
    editor.controller.document = Document.fromJson([
      {'insert': '$text\n'},
    ]);
  }

  String editorText(WidgetTester tester) => tester
      .widget<LogEditor>(find.byType(LogEditor))
      .controller
      .document
      .toPlainText()
      .trim();

  Finder photoField(int index) => find
      .descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      )
      .at(index);

  Future<void> openProblems(WidgetTester tester) async {
    await tester.tap(tile('Report a problem'));
    await tester.pumpAndSettle();
  }

  Future<void> pickProblem(WidgetTester tester, String label) async {
    await openProblems(tester);
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> addPhoto(WidgetTester tester) async {
    await reveal(tester, find.text('Add photo'));
    await tester.tap(find.text('Add photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();
  }

  testWidgets('the loading state shows while the form is fetched', (
    tester,
  ) async {
    logger.formGate = Completer();
    await open(tester, settle: false);

    expect(find.text('Opening the log form…'), findsOneWidget);
    expect(find.text('SideTracked - New Malden'), findsOneWidget);

    logger.formGate!.complete(logger.form);
    await tester.pumpAndSettle();
    expect(find.text('Found it'), findsOneWidget);
  });

  testWidgets('a failed fetch shows Retry and Retry asks again', (
    tester,
  ) async {
    logger.formError = SearchFailedException(500);
    await open(tester);

    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('SideTracked - New Malden'), findsOneWidget);
    logger.formError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Found it'), findsOneWidget);
    expect(logger.formCalls, 2);
  });

  testWidgets('a dead session on open says it once and Sign in leaves', (
    tester,
  ) async {
    logger.formError = SessionExpiredException();
    await open(tester);

    expect(find.textContaining('session has expired'), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(sessionExpired, isTrue);
    expect(find.byType(LogCacheScreen), findsNothing);
  });

  testWidgets('a page with no types offers only Close', (tester) async {
    logger.form = const LogFormInfo(logTypes: []);
    await open(tester);

    expect(
      find.text('The site does not offer a log for this cache.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(result, isNull);
    expect(find.byType(LogCacheScreen), findsNothing);
  });

  for (final (name, types, label) in [
    ('Found it', [2, 3, 4, 45], 'Post find'),
    ('without Found it', [3, 4], 'Post DNF'),
  ]) {
    testWidgets('$name selects the matching default type', (tester) async {
      logger.form = LogFormInfo(logTypes: types);
      await open(tester);

      expect(find.text(label), findsOneWidget);
    });
  }

  testWidgets('choosing a type changes the button', (tester) async {
    await open(tester);

    await tester.tap(find.text('Write note'));
    await tester.pump();

    expect(find.text('Post note'), findsOneWidget);
  });

  testWidgets('a long label at 2x does not overflow the grid', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    logger.form = const LogFormInfo(logTypes: [22]);
    await open(tester);

    expect(find.text('Post log'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty log shows the inline error and posts nothing', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(
      find.text('Add a comment before posting', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      tester.state<LogEditorState>(find.byType(LogEditor)).hasFocus,
      isTrue,
    );
    expect(logger.createCalls, 0);
  });

  testWidgets('typed html tags become markdown before posting', (tester) async {
    await open(tester);
    type(tester, '<p>Found <strong>it</strong></p>');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.lastDraft!.markdown, 'Found **it**');
  });

  testWidgets('posting sends the draft and pops with the type', (tester) async {
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(result, 2);
    expect(logger.lastDraft!.typeId, 2);
    expect(logger.lastDraft!.markdown, contains('TFTC'));
  });

  testWidgets('a successful post shows the check before it closes', (
    tester,
  ) async {
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pump();

    expect(find.byKey(const ValueKey('log-success')), findsOneWidget);
    expect(find.text('Log posted'), findsOneWidget);

    await tester.pump(AppMotion.emphasized);
    await tester.pumpAndSettle();
    expect(result, 2);
  });

  testWidgets('the post success skips its hold when animations are off', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pump();

    expect(find.byKey(const ValueKey('log-success')), findsNothing);
    expect(result, 2);
  });

  testWidgets('disposing during the success hold does not throw', (
    tester,
  ) async {
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pump();
    expect(find.byKey(const ValueKey('log-success')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(AppMotion.emphasized);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('a refusal keeps the form and shows its message', (tester) async {
    logger.createError = const LogPostException(
      'You already logged this cache.',
    );
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(find.text('You already logged this cache.'), findsOneWidget);
    expect(find.byType(LogCacheScreen), findsOneWidget);
  });

  testWidgets('a timeout shows the unknown state and never retries alone', (
    tester,
  ) async {
    logger.createError = TimeoutException('t');
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(find.textContaining('may have been posted'), findsOneWidget);
    expect(logger.createCalls, 1);

    await tester.tap(find.text('Post again'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Post again'),
      ),
    );
    await tester.pumpAndSettle();

    expect(logger.createCalls, 2);
  });

  testWidgets('a 5xx with a site message is an unknown result', (tester) async {
    logger.createError = const LogPostException(
      'Internal server error',
      statusCode: 500,
    );
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(find.textContaining('may have been posted'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Post find'))
          .onPressed,
      isNull,
    );
    expect(logger.createCalls, 1);
  });

  testWidgets('a dead session offers Sign in and does not pop alone', (
    tester,
  ) async {
    logger.createError = SessionExpiredException();
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(find.textContaining('session has expired'), findsOneWidget);
    expect(find.byType(LogCacheScreen), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(sessionExpired, isTrue);
    expect(find.byType(LogCacheScreen), findsNothing);
  });

  testWidgets('a picked day reaches the draft at noon', (tester) async {
    await open(tester);
    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();

    final dialog = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(dialog.firstDate, DateTime(2000));

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    type(tester, 'TFTC');
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    final previous = DateTime(now.year, now.month - 1);
    expect(
      logger.lastDraft!.date,
      DateTime(previous.year, previous.month, 15, 12),
    );
  });

  testWidgets('closing with text asks to discard', (tester) async {
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Discard this log?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(LogCacheScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(result, isNull);
    expect(find.byType(LogCacheScreen), findsNothing);
  });

  testWidgets('a problem log asks before posting', (tester) async {
    logger.form = const LogFormInfo(logTypes: [45]);
    await open(tester);
    await tester.tap(tile('Report a problem'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    type(tester, 'Logbook is full');
    await tester.pump();

    await tester.tap(find.text('Post log'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Report a problem?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(logger.createCalls, 0);

    await tester.tap(find.text('Post log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();
    expect(logger.createCalls, 1);
  });

  testWidgets('the source sheet offers camera and gallery', (tester) async {
    await open(tester);
    await reveal(tester, find.text('Add photo'));
    await tester.tap(find.text('Add photo'));
    await tester.pumpAndSettle();

    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('Choose from gallery'), findsOneWidget);
  });

  testWidgets('adding a gallery photo puts a tile on the form', (tester) async {
    await open(tester);
    await addPhoto(tester);

    expect(find.byKey(const ValueKey('photo-0')), findsOneWidget);
    expect(picker.calls, 1);
    expect(picker.lastSource, LogPhotoSource.gallery);
  });

  testWidgets('a photo with no caption gets the c:geo default title', (
    tester,
  ) async {
    await open(tester);
    await addPhoto(tester);
    type(tester, 'TFTC');
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.describeCalls, 1);
    expect(logger.describedName, 'Image');
    expect(logger.describedDescription, '');
    expect(result, 2);
  });

  testWidgets('a second uncaptioned photo is titled Image 2', (tester) async {
    await open(tester);
    await addPhoto(tester);
    await addPhoto(tester);
    type(tester, 'TFTC');
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.describeCalls, 2);
    expect(logger.describedName, 'Image 2');
    expect(result, 2);
  });

  testWidgets('a caption is saved on the photo', (tester) async {
    await open(tester);
    await addPhoto(tester);

    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();
    await tester.enterText(photoField(0), 'Red Bug');
    await tester.enterText(photoField(1), 'On the trail');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.describeCalls, 1);
    expect(logger.describedName, 'Red Bug');
    expect(logger.describedDescription, 'On the trail');
    expect(result, 2);
  });

  testWidgets('photo details use the site length limits', (tester) async {
    await open(tester);
    await addPhoto(tester);
    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(photoField(0)).maxLength, 50);
    expect(tester.widget<TextField>(photoField(1)).maxLength, 125);
  });

  testWidgets('removing a photo takes it out', (tester) async {
    await open(tester);
    await addPhoto(tester);

    await tester.tap(find.byKey(const ValueKey('remove-photo-0')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('photo-0')), findsNothing);
  });

  testWidgets('the tenth photo disables Add', (tester) async {
    await open(tester);
    for (var index = 0; index < 10; index++) {
      await addPhoto(tester);
    }

    expect(
      find.text('10 photos is the limit', skipOffstage: false),
      findsOneWidget,
    );
    expect(find.text('Add photo', skipOffstage: false), findsNothing);
  });

  testWidgets(
    'a failed upload reports partial success and does not post again',
    (tester) async {
      logger.failUploadOnCall = 2;
      logger.uploadError = Exception('no');
      await open(tester);
      await addPhoto(tester);
      await addPhoto(tester);
      type(tester, 'TFTC');
      await tester.pump();

      await tester.tap(find.text('Post find'));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 photo did not upload'), findsOneWidget);
      expect(find.text('Retry photos'), findsOneWidget);
      expect(logger.createCalls, 1);

      logger.failUploadOnCall = null;
      logger.uploadError = null;
      await tester.tap(find.text('Retry photos'));
      await tester.pumpAndSettle();

      expect(logger.uploadCalls, 3);
      expect(result, 2);
    },
  );

  testWidgets('a photo upload timeout is not retried into a duplicate', (
    tester,
  ) async {
    logger.uploadError = TimeoutException('slow');
    await open(tester);
    await addPhoto(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.uploadCalls, 1);
    expect(find.textContaining('may have uploaded'), findsOneWidget);
    expect(find.text('Retry photos'), findsNothing);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(logger.uploadCalls, 1);
    expect(result, 2);
  });

  for (final (name, error) in <(String, Object)>[
    ('timeout', TimeoutException('slow')),
    ('connection error', ClientException('gone')),
  ]) {
    testWidgets('a photo upload $name does not skip the next photo', (
      tester,
    ) async {
      logger.failUploadOnCall = 1;
      logger.uploadError = error;
      await open(tester);
      await addPhoto(tester);
      await addPhoto(tester);
      type(tester, 'TFTC');
      await tester.pump();

      await tester.tap(find.text('Post find'));
      await tester.pumpAndSettle();

      expect(logger.uploadCalls, 2);
      expect(logger.describeCalls, 1);
      expect(find.textContaining('1 photo may have uploaded'), findsOneWidget);
      expect(find.text('Retry photos'), findsNothing);
    });
  }

  testWidgets('retrying photos stays busy while one photo is uncertain', (
    tester,
  ) async {
    logger.uploadErrorsByCall[1] = TimeoutException('slow');
    logger.uploadErrorsByCall[2] = Exception('no');
    await open(tester);
    await addPhoto(tester);
    await addPhoto(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.uploadCalls, 2);
    expect(find.text('Retry photos'), findsOneWidget);

    logger.uploadGate = Completer<void>();
    await tester.tap(find.text('Retry photos'));
    await tester.pump();

    expect(find.text('Done'), findsNothing);
    logger.uploadGate!.complete();
    await tester.pumpAndSettle();

    expect(logger.uploadCalls, 3);
    expect(find.textContaining('1 photo may have uploaded'), findsOneWidget);
    expect(find.text('Retry photos'), findsNothing);
  });

  testWidgets('a dead session during upload offers Sign in, not Retry', (
    tester,
  ) async {
    logger.failUploadOnCall = 1;
    logger.uploadError = SessionExpiredException();
    await open(tester);
    await addPhoto(tester);
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.createCalls, 1);
    expect(find.text('Retry photos'), findsNothing);
    expect(find.textContaining('Log posted'), findsOneWidget);
    expect(sessionExpired, isFalse);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(sessionExpired, isTrue);
    expect(result, 2);
  });

  LogFormInfo pageWithTrackables(int count, {int? total}) => LogFormInfo(
    logTypes: const [2],
    totalTrackables: total ?? count,
    trackables: [
      for (var index = 0; index < count; index++)
        InventoryTrackable(referenceCode: 'TB$index', name: 'Bug $index'),
    ],
  );

  testWidgets('the log page twenty trackables appear', (tester) async {
    logger.form = pageWithTrackables(20);
    await open(tester);

    expect(find.text('Bug 0', skipOffstage: false), findsOneWidget);
    expect(logger.inventoryCalls, 0);
  });

  for (final (name, form, inventory, shown) in [
    (
      'an empty page',
      const LogFormInfo(logTypes: [2]),
      const [InventoryTrackable(referenceCode: 'TB9', name: 'Bug 9')],
      'Bug 9',
    ),
    (
      'more than twenty',
      pageWithTrackables(20, total: 21),
      [
        for (var index = 0; index < 21; index++)
          InventoryTrackable(referenceCode: 'TB$index', name: 'Bug $index'),
      ],
      'Bug 20',
    ),
  ]) {
    testWidgets('$name loads the full inventory', (tester) async {
      logger.form = form;
      logger.inventory = inventory;
      await open(tester);

      expect(logger.inventoryCalls, 1);
      expect(find.text(shown, skipOffstage: false), findsOneWidget);
    });
  }

  for (final (action, kind) in [
    ('Visit', TrackableActionKind.visit),
    ('Drop', TrackableActionKind.drop),
  ]) {
    testWidgets('$action reaches the draft as ${kind.name}', (tester) async {
      logger.form = pageWithTrackables(1);
      await open(tester);
      await reveal(tester, find.byKey(const ValueKey('trackable-TB0')));
      await tester.tap(find.text('Do nothing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action).last);
      await tester.pumpAndSettle();
      type(tester, 'TFTC');
      await tester.pump();

      await tester.tap(find.text('Post find'));
      await tester.pumpAndSettle();

      expect(logger.lastDraft!.trackables.single.kind, kind);
    });
  }

  testWidgets('a trackable dropdown names its trackable', (tester) async {
    logger.form = pageWithTrackables(1);
    final handle = tester.ensureSemantics();
    await open(tester);
    await reveal(tester, find.byKey(const ValueKey('trackable-TB0')));

    expect(find.bySemanticsLabel(RegExp('Action for Bug 0')), findsOneWidget);

    handle.dispose();
  });

  testWidgets('a trackable failure does not block or sign out', (tester) async {
    logger.form = pageWithTrackables(20, total: 21);
    logger.inventoryError = SessionExpiredException();
    await open(tester);

    expect(sessionExpired, isFalse);
    expect(
      find.text('Could not load your trackables', skipOffstage: false),
      findsOneWidget,
    );
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.createCalls, 1);
    expect(logger.lastDraft!.trackables, isEmpty);
  });

  testWidgets('a restored trackable action posts when the inventory fails', (
    tester,
  ) async {
    logger.form = pageWithTrackables(20, total: 21);
    logger.inventoryError = Exception('no');
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 2,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'TFTC',
        trackables: const {'TB20': TrackableActionKind.visit},
      ),
    );
    await open(tester);

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.lastDraft!.trackables.single.referenceCode, 'TB20');
    expect(logger.lastDraft!.trackables.single.kind, TrackableActionKind.visit);
  });

  testWidgets('the favourite row needs premium, a find and points', (
    tester,
  ) async {
    premium();
    await open(tester);

    expect(
      find.text('Add a favourite point', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text('Uses one of your 3 favourite points', skipOffstage: false),
      findsOneWidget,
    );
  });

  for (final (name, prepare) in <(String, Future<void> Function(WidgetTester))>[
    (
      'a basic account',
      (tester) async {
        logger.profileValue = const UserProfile(
          username: 'TestCacher',
          referenceCode: 'PR1',
        );
        await open(tester);
      },
    ),
    (
      'zero points',
      (tester) async {
        premium(points: 0);
        await open(tester);
      },
    ),
    (
      'a note',
      (tester) async {
        premium();
        await open(tester);
        await tester.tap(find.text('Write note'));
        await tester.pump();
      },
    ),
  ]) {
    testWidgets('$name hides the favourite row', (tester) async {
      await prepare(tester);

      expect(
        find.text('Add a favourite point', skipOffstage: false),
        findsNothing,
      );
    });
  }

  testWidgets('the favourite switch reaches the draft', (tester) async {
    premium();
    await open(tester);
    await reveal(tester, find.text('Add a favourite point'));
    await tester.tap(find.text('Add a favourite point'));
    await tester.pump();
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.lastDraft!.favorite, isTrue);
  });

  testWidgets(
    'removing a photo during the upload does not crash or post again',
    (tester) async {
      logger.uploadGate = Completer();
      await open(tester);
      await addPhoto(tester);
      await addPhoto(tester);
      type(tester, 'TFTC');
      await tester.pump();
      await tester.tap(find.text('Post find'));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('remove-photo-0')));
      await tester.pump();
      expect(tester.takeException(), isNull);

      logger.uploadGate!.complete();
      await tester.pumpAndSettle();

      expect(logger.createCalls, 1);
      expect(result, 2);
    },
  );

  test('a past day is noon and today keeps the time', () {
    final now = DateTime(2026, 12, 7, 14, 5);

    expect(logDateFor(DateTime(2026, 12, 1), now), DateTime(2026, 12, 1, 12));
    expect(logDateFor(DateTime(2026, 12, 7), now), now);
  });

  testWidgets('closing after a photo failure returns the posted type', (
    tester,
  ) async {
    logger.failUploadOnCall = 1;
    logger.uploadError = Exception('no');
    await open(tester);
    await addPhoto(tester);
    type(tester, 'TFTC');
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsNothing);
    expect(result, 2);
  });

  testWidgets('two Post taps open one confirmation and one log', (
    tester,
  ) async {
    logger.form = const LogFormInfo(logTypes: [45]);
    await open(tester);
    type(tester, 'Logbook full');
    await tester.pump();

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Post log'),
    );
    button.onPressed!();
    button.onPressed!();
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();

    expect(logger.createCalls, 1);
    expect(result, 45);
  });

  testWidgets('a type change alone asks to discard', (tester) async {
    await open(tester);
    await tester.tap(tile("Didn't find it"));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('a pause during the upload does not restore a posted draft', (
    tester,
  ) async {
    logger.uploadGate = Completer();
    await open(tester);
    await addPhoto(tester);
    type(tester, 'TFTC');
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(store.saved['GC12345'], isNull);

    logger.uploadGate!.complete();
    await tester.pumpAndSettle();
    expect(result, 2);
  });

  testWidgets('a pause during the success hold keeps a posted draft gone', (
    tester,
  ) async {
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pump();
    expect(find.byKey(const ValueKey('log-success')), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(store.saved['GC12345'], isNull);
  });

  testWidgets('Done reports the posted type, not the one selected later', (
    tester,
  ) async {
    logger.failUploadOnCall = 1;
    logger.uploadError = Exception('no');
    await open(tester);
    await addPhoto(tester);
    expect(find.byKey(const ValueKey('photo-0')), findsOneWidget);
    type(tester, 'TFTC');
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(find.byType(LogCacheScreen), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 1200));
    await tester.pumpAndSettle();
    expect(
      tester.widget<LogTypeGrid>(find.byType(LogTypeGrid)).enabled,
      isFalse,
    );
    expect(tester.widget<LogEditor>(find.byType(LogEditor)).enabled, isFalse);
    await tester.tap(find.text("Didn't find it"));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(result, 2);
  });

  testWidgets('a premium edit keeps its favourite when points fail to load', (
    tester,
  ) async {
    logger.profileValue = const UserProfile(
      username: 'TestCacher',
      referenceCode: 'PR1',
      isPremium: true,
    );
    logger.favoriteError = Exception('no points');
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 2,
        date: DateTime(2026, 12, 1, 12),
        html: '<p>TFTC</p>',
        favorite: true,
      ),
    );

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.lastUpdateDraft!.favorite, isTrue);
    expect(logger.lastUpdateDraft!.includeFavorite, isTrue);
  });

  testWidgets('picking the same day on an edit leaves it unchanged', (
    tester,
  ) async {
    final now = DateTime.now();
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 3,
        date: now,
        html: '<p>TFTC</p>',
        favorite: false,
      ),
    );
    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsNothing);
    expect(find.byType(LogCacheScreen), findsNothing);
  });

  testWidgets('changing the day away and back on an edit is not dirty', (
    tester,
  ) async {
    final now = DateTime.now();
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 3,
        date: now,
        html: '<p>TFTC</p>',
        favorite: false,
      ),
    );
    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${now.day}').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsNothing);
    expect(find.byType(LogCacheScreen), findsNothing);
  });

  testWidgets('a profile failure hides the favourite and does not sign out', (
    tester,
  ) async {
    logger.profileValue = const UserProfile(
      username: 'TestCacher',
      referenceCode: 'PR1',
      isPremium: true,
    );
    logger.profileError = SessionExpiredException();
    await open(tester);

    expect(
      find.text('Add a favourite point', skipOffstage: false),
      findsNothing,
    );
    expect(sessionExpired, isFalse);
  });

  testWidgets('typing does not rebuild the form', (tester) async {
    await open(tester);
    final before = tester.widget<LogEditor>(find.byType(LogEditor));

    type(tester, 'TFTC');
    await tester.pump();

    expect(
      identical(tester.widget<LogEditor>(find.byType(LogEditor)), before),
      isTrue,
    );
  });

  testWidgets('a failed caption can be retried without posting again', (
    tester,
  ) async {
    logger.describeError = Exception('no');
    await open(tester);
    await addPhoto(tester);
    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();
    await tester.enterText(photoField(0), 'Red Bug');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(find.textContaining("photo's details did not save"), findsOneWidget);
    expect(find.text('Retry photos'), findsOneWidget);
    expect(logger.createCalls, 1);

    logger.describeError = null;
    await tester.tap(find.text('Retry photos'));
    await tester.pumpAndSettle();

    expect(logger.describeCalls, 2);
    expect(logger.uploadCalls, 1);
    expect(result, 2);
  });

  testWidgets('a dead session on a caption save offers Sign in', (
    tester,
  ) async {
    logger.describeError = SessionExpiredException();
    await open(tester);
    await addPhoto(tester);
    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();
    await tester.enterText(photoField(0), 'Red Bug');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    type(tester, 'TFTC');
    await tester.pump();

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logger.createCalls, 1);
    expect(find.text('Retry photos'), findsNothing);
    expect(find.textContaining('Log posted'), findsOneWidget);
    expect(sessionExpired, isFalse);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(sessionExpired, isTrue);
    expect(result, 2);
  });

  testWidgets('the form waits for a saved draft before it opens', (
    tester,
  ) async {
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 3,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'saved text',
      ),
    );
    store.readGate = Completer<void>();
    await open(tester, settle: false);
    await tester.pump();

    expect(find.text('Opening the log form…'), findsOneWidget);
    expect(find.byType(LogEditor), findsNothing);

    store.readGate!.complete();
    await tester.pumpAndSettle();

    expect(editorText(tester), 'saved text');
  });

  testWidgets('a saved draft opens when the form fetch fails', (tester) async {
    seedOfflineDraft();
    await open(tester);

    expect(editorText(tester), 'offline words');
    expect(find.text('Offline. Showing your saved draft.'), findsOneWidget);
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.text('Logbook is wet'), findsOneWidget);
    expect(find.text(formatDate(DateTime(2026, 11, 1, 12))), findsOneWidget);
    expect(find.text('Post log'), findsOneWidget);
    expect(find.text('Post find'), findsNothing);
  });

  testWidgets('Retry after an offline draft recovers the site form', (
    tester,
  ) async {
    seedOfflineDraft();
    await open(tester);

    expect(find.text('Offline. Showing your saved draft.'), findsOneWidget);
    expect(editorText(tester), 'offline words');
    expect(find.text('Logbook is wet'), findsOneWidget);

    type(tester, 'edited ');
    logger.formError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Offline. Showing your saved draft.'), findsNothing);
    expect(tile('Found it'), findsOneWidget);
    expect(editorText(tester), 'edited offline words');
    expect(find.text('Logbook is wet'), findsOneWidget);
    expect(find.text(formatDate(DateTime(2026, 11, 1, 12))), findsOneWidget);
    expect(find.text('Post log'), findsOneWidget);
    expect(logger.formCalls, 2);
  });

  testWidgets('closing an untouched offline draft asks before clearing', (
    tester,
  ) async {
    logger.formError = ClientException('offline');
    store.seed(
      'GC12345',
      SavedLogDraft(typeId: 3, date: DateTime.now(), markdown: ''),
    );
    await open(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsOneWidget);
    expect(store.saved['GC12345'], isNotNull);
  });

  testWidgets('Retry keeps the draft when it is still in flight and closes', (
    tester,
  ) async {
    logger.formError = ClientException('offline');
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 7,
        date: DateTime.now(),
        markdown: '',
        problem: 'archive',
      ),
    );
    await open(tester);

    logger.formError = null;
    logger.formGate = Completer<LogFormInfo>();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.tap(find.byTooltip('Close'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Discard this log?'), findsOneWidget);
    expect(store.saved['GC12345'], isNotNull);
    logger.formGate!.complete(logger.form);
  });

  testWidgets('Retry falls back when the saved type is not offered', (
    tester,
  ) async {
    seedOfflineDraft();
    await open(tester);

    logger.form = const LogFormInfo(logTypes: [2, 3]);
    logger.formError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Post find'), findsOneWidget);
    expect(find.text('Post log'), findsNothing);
    expect(find.text('Logbook is wet'), findsNothing);
    expect(editorText(tester), 'offline words');
  });

  testWidgets('a saved draft comes back', (tester) async {
    logger.form = LogFormInfo(
      logTypes: const [2, 3],
      totalTrackables: 1,
      trackables: const [
        InventoryTrackable(referenceCode: 'TB0', name: 'Bug 0'),
      ],
    );
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 3,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'TFTC',
        trackables: const {'TB0': TrackableActionKind.visit},
      ),
    );
    await open(tester);

    expect(find.text('Post DNF'), findsOneWidget);
    expect(
      find.textContaining('TFTC', findRichText: true, skipOffstage: false),
      findsOneWidget,
    );
    expect(find.text('Visit', skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('Post DNF'));
    await tester.pumpAndSettle();
    expect(logger.lastDraft!.date, DateTime(2026, 11, 1, 12));
  });

  testWidgets('a draft from another account is not restored', (tester) async {
    await writeDraftAccount('TestCacher');
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 3,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'other account draft',
      ),
      account: 'TestCacher',
    );
    logger.profileValue = const UserProfile(username: 'OtherCacher');
    await open(tester);

    expect(editorText(tester), isEmpty);
    expect(store.saved['GC12345'], isNull);
    expect(await readDraftAccount(), 'OtherCacher');
  });

  testWidgets('first sign-in keeps a legacy unscoped draft', (tester) async {
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 3,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'legacy draft',
      ),
      account: null,
    );
    await open(tester);

    expect(editorText(tester), isEmpty);
    expect(store.saved['GC12345'], isNotNull);
    expect(await readDraftAccount(), 'TestCacher');
  });

  testWidgets('a draft from the same account is restored after expiry', (
    tester,
  ) async {
    await writeDraftAccount('TestCacher');
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 3,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'same account draft',
      ),
    );
    await open(tester);

    expect(editorText(tester), 'same account draft');
    expect(store.saved['GC12345'], isNotNull);
    expect(await readDraftAccount(), 'TestCacher');
  });

  testWidgets('a stored account finds the draft when the profile fails', (
    tester,
  ) async {
    await writeDraftAccount('TestCacher');
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 3,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'offline account draft',
      ),
    );
    logger.profileError = Exception('offline');
    await open(tester);

    expect(editorText(tester), 'offline account draft');
  });

  testWidgets('a saved type no longer offered falls back', (tester) async {
    logger.form = const LogFormInfo(logTypes: [2]);
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 3,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'TFTC',
      ),
    );
    await open(tester);

    expect(find.text('Post find'), findsOneWidget);
  });

  testWidgets('typing writes the draft', (tester) async {
    await open(tester);
    type(tester, 'TFTC');
    await tester.pump(const Duration(milliseconds: 500));

    expect(store.writes, 1);
    expect(store.saved['GC12345']!.markdown, contains('TFTC'));
  });

  testWidgets('formatting a draft writes it again', (tester) async {
    await open(tester);
    type(tester, 'Found it');
    await tester.pump(const Duration(milliseconds: 500));
    expect(store.writes, 1);

    final editor = tester.widget<LogEditor>(find.byType(LogEditor));
    editor.controller.updateSelection(
      const TextSelection(baseOffset: 0, extentOffset: 8),
      ChangeSource.local,
    );
    await tester.pump();
    final bold = tester
        .widgetList<QuillToolbarToggleStyleButton>(
          find.byType(QuillToolbarToggleStyleButton),
        )
        .firstWhere((button) => button.attribute == Attribute.bold);
    await tester.tap(find.byWidget(bold));
    await tester.pump(const Duration(milliseconds: 500));

    expect(store.writes, 2);
    expect(store.saved['GC12345']!.markdown, '**Found it**');
  });

  testWidgets('pausing the app writes the draft', (tester) async {
    await open(tester);
    type(tester, 'TFTC');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(store.writes, greaterThanOrEqualTo(1));
    expect(store.saved['GC12345']!.markdown, contains('TFTC'));
  });

  testWidgets('closing while the form is loading keeps the saved draft', (
    tester,
  ) async {
    logger.formGate = Completer();
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 2,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'TFTC',
      ),
    );
    await open(tester, settle: false);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.byType(LogCacheScreen), findsNothing);
    expect(store.saved['GC12345'], isNotNull);
    expect(store.clears, 0);
    logger.formGate!.complete(logger.form);
  });

  testWidgets('clearing a restored draft then closing drops it', (
    tester,
  ) async {
    store.seed(
      'GC12345',
      SavedLogDraft(typeId: 2, date: DateTime.now(), markdown: 'old text'),
    );
    await open(tester);
    setText(tester, '');
    await tester.pump();

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsNothing);
    expect(store.saved['GC12345'], isNull);
  });

  testWidgets('system back on a cleared draft drops it', (tester) async {
    await open(tester);
    type(tester, 'old text');
    await tester.pump(const Duration(milliseconds: 500));
    expect(store.saved['GC12345'], isNotNull);
    setText(tester, '');
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsNothing);
    expect(store.saved['GC12345'], isNull);
  });

  LogEditTarget editTarget({
    List<LogEditPhoto> photos = const [],
    String html = '<p>TFTC</p>',
    bool favorite = false,
  }) => LogEditTarget(
    code: 'GL1',
    typeId: 3,
    date: DateTime(2026, 12, 1, 12),
    html: html,
    favorite: favorite,
    photos: photos,
  );

  final sampleEdit = editTarget(
    photos: const [
      LogEditPhoto(
        guid: 'img-1-0',
        url: 'https://example.test/photo.jpg',
        name: 'Image',
      ),
    ],
  );

  testWidgets('edit mode prefills the log and saves changes', (tester) async {
    await open(tester, editing: sampleEdit);

    expect(find.text('Save changes'), findsOneWidget);
    expect(find.text("Didn't find it"), findsOneWidget);
    expect(
      find.textContaining('TFTC', findRichText: true, skipOffstage: false),
      findsOneWidget,
    );
    await reveal(tester, find.byKey(const ValueKey('photo-0')));
    expect(find.byKey(const ValueKey('photo-0')), findsOneWidget);

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.createCalls, 0);
    expect(logger.lastUpdateCode, 'GL1');
    expect(logger.lastUpdateDraft!.imageGuids, ['img-1-0']);
    expect(logger.uploadCalls, 0);
    expect(logger.describeCalls, 0);
    expect(logger.deletePhotoCalls, 0);
    expect(store.clears, 0);
  });

  testWidgets('editing paragraphs keeps blank lines on save', (tester) async {
    await open(tester, editing: editTarget(html: '<p>One</p><p>Two</p>'));

    expect(editorText(tester), 'One\n\nTwo');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.lastUpdateDraft!.markdown, 'One\n\nTwo');
  });

  testWidgets('an edit reads the log edit page and keeps its type', (
    tester,
  ) async {
    logger.form = const LogFormInfo(logTypes: [2, 4]);
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 10,
        date: DateTime(2026, 12, 1, 12),
        html: '<p>TFTC</p>',
        favorite: false,
      ),
    );

    expect(logger.lastFormCode, 'GL1');
    expect(find.text('Attended'), findsOneWidget);
  });

  for (final (name, favorite, premium, expectedFavorite, expectedInclude) in [
    (
      'editing a favourite log keeps its favourite point',
      true,
      false,
      true,
      false,
    ),
    (
      'a basic account edit omits usedFavoritePoint',
      false,
      false,
      false,
      false,
    ),
    (
      'a premium edit without a favourite sends false',
      false,
      true,
      false,
      true,
    ),
  ]) {
    testWidgets(name, (tester) async {
      logger.profileValue = UserProfile(
        username: 'TestCacher',
        isPremium: premium,
      );
      await open(
        tester,
        editing: LogEditTarget(
          code: 'GL1',
          typeId: 2,
          date: DateTime(2026, 12, 1, 12),
          html: '<p>TFTC</p>',
          favorite: favorite,
        ),
      );

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(logger.lastUpdateDraft!.favorite, expectedFavorite);
      expect(logger.lastUpdateDraft!.includeFavorite, expectedInclude);
    });
  }

  testWidgets('edit mode removes an existing photo on save', (tester) async {
    await open(
      tester,
      editing: editTarget(
        photos: const [
          LogEditPhoto(guid: 'g1', url: 'https://example.test/1.jpg'),
          LogEditPhoto(guid: 'g2', url: 'https://example.test/2.jpg'),
        ],
      ),
    );

    await reveal(tester, find.byKey(const ValueKey('remove-photo-0')));
    await tester.tap(find.byKey(const ValueKey('remove-photo-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.lastUpdateDraft!.imageGuids, ['g2']);
    expect(logger.uploadCalls, 0);
    expect(logger.deletePhotoCalls, 1);
    expect(logger.deletedPhotoCode, 'GL1');
    expect(logger.deletedPhotoGuid, 'g1');
    expect(result, 3);
  });

  testWidgets('edit mode uploads a newly added photo after saving', (
    tester,
  ) async {
    logger.uploadedGuid = 'g9';
    await open(tester, editing: sampleEdit);
    await addPhoto(tester);

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.lastUpdateDraft!.imageGuids, ['img-1-0']);
    expect(logger.uploadCalls, 1);
    expect(logger.lastUploadedCode, 'GL1');
    expect(logger.deletePhotoCalls, 0);
    expect(result, 3);
  });

  testWidgets('edit mode saves a changed caption on an existing photo', (
    tester,
  ) async {
    await open(tester, editing: sampleEdit);
    await reveal(tester, find.byKey(const ValueKey('photo-0')));
    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();
    await tester.enterText(photoField(0), 'The view');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.uploadCalls, 0);
    expect(logger.describeCalls, 1);
    expect(logger.describedName, 'The view');
    expect(logger.lastUpdateDraft!.imageGuids, ['img-1-0']);
    expect(result, 3);
  });

  testWidgets('edit photo changes run in c:geo order', (tester) async {
    logger.uploadedGuid = 'g9';
    await open(
      tester,
      editing: editTarget(
        photos: const [
          LogEditPhoto(
            guid: 'g1',
            url: 'https://example.test/1.jpg',
            name: 'One',
          ),
          LogEditPhoto(
            guid: 'g2',
            url: 'https://example.test/2.jpg',
            name: 'Two',
          ),
        ],
      ),
    );
    await reveal(tester, find.byKey(const ValueKey('remove-photo-1')));
    await tester.tap(find.byKey(const ValueKey('remove-photo-1')));
    await tester.pumpAndSettle();
    await addPhoto(tester);
    await tester.tap(find.byKey(const ValueKey('photo-1')));
    await tester.pumpAndSettle();
    await tester.enterText(photoField(0), 'New photo');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.calls, ['update', 'upload', 'describe', 'delete']);
    expect(result, 3);
  });

  testWidgets('an uncertain upload does not delete removed photos', (
    tester,
  ) async {
    logger.uploadError = TimeoutException('slow');
    await open(tester, editing: sampleEdit);
    await reveal(tester, find.byKey(const ValueKey('remove-photo-0')));
    await tester.tap(find.byKey(const ValueKey('remove-photo-0')));
    await tester.pumpAndSettle();
    await addPhoto(tester);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.uploadCalls, 1);
    expect(logger.deletePhotoCalls, 0);
    expect(find.textContaining('may have uploaded'), findsOneWidget);
  });

  testWidgets('a failed photo upload does not delete removed photos', (
    tester,
  ) async {
    logger.uploadError = Exception('no');
    await open(tester, editing: sampleEdit);
    await reveal(tester, find.byKey(const ValueKey('remove-photo-0')));
    await tester.tap(find.byKey(const ValueKey('remove-photo-0')));
    await tester.pumpAndSettle();
    await addPhoto(tester);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.uploadCalls, 1);
    expect(logger.deletePhotoCalls, 0);
    expect(find.textContaining('did not upload'), findsOneWidget);

    logger.uploadError = null;
    await tester.tap(find.text('Retry photos'));
    await tester.pumpAndSettle();

    expect(logger.uploadCalls, 2);
    expect(logger.deletePhotoCalls, 1);
    expect(result, 3);
  });

  testWidgets('reverting a caption change does not save the photo again', (
    tester,
  ) async {
    await open(
      tester,
      editing: editTarget(
        photos: const [
          LogEditPhoto(
            guid: 'g1',
            url: 'https://example.test/photo.jpg',
            name: 'The gate',
          ),
        ],
      ),
    );
    await reveal(tester, find.byKey(const ValueKey('photo-0')));
    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();
    await tester.enterText(photoField(0), 'Changed');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();
    await tester.enterText(photoField(0), 'The gate');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.describeCalls, 0);
    expect(result, 3);
  });

  testWidgets('a failed photo delete can be retried', (tester) async {
    logger.deletePhotoError = const LogPostException('No');
    await open(tester, editing: sampleEdit);
    await reveal(tester, find.byKey(const ValueKey('remove-photo-0')));
    await tester.tap(find.byKey(const ValueKey('remove-photo-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.textContaining('could not be removed'), findsOneWidget);
    expect(logger.updateCalls, 1);
    expect(result, isNull);

    logger.deletePhotoError = null;
    await tester.tap(find.text('Retry photos'));
    await tester.pumpAndSettle();

    expect(logger.deletePhotoCalls, 2);
    expect(result, 3);
  });

  testWidgets('discarding an edit keeps a pending draft', (tester) async {
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 2,
        date: DateTime(2026, 12, 7, 12),
        markdown: 'draft',
      ),
    );
    await open(tester, editing: sampleEdit);
    type(tester, ' changed');
    await tester.pump();

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(store.clears, 0);
    expect(store.saved['GC12345'], isNotNull);
  });

  testWidgets('an edited log says the point is already spent', (tester) async {
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 2,
        date: DateTime(2026, 12, 1, 12),
        html: '<p>TFTC</p>',
        favorite: true,
      ),
    );

    expect(
      find.text('This log used a favourite point', skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('an update that times out but landed finishes', (tester) async {
    logger.updateError = TimeoutException('slow');
    logger.myLogs = [
      CacheLog(
        type: "Didn't find it",
        author: 'TestCacher',
        date: '2026-12-01',
        text: '<p>TFTC</p>',
        code: 'GL1',
      ),
    ];
    await open(
      tester,
      editing: sampleEdit,
      details: const CacheDetails(geocode: 'GC12345', userToken: 'tkn-1'),
    );

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(result, 3);
  });

  testWidgets('a landed edit matches text with HTML entities', (tester) async {
    logger.updateError = TimeoutException('slow');
    logger.myLogs = [
      CacheLog(
        type: "Didn't find it",
        author: 'TestCacher',
        date: '2026-12-01',
        text: '<p>Tom &amp; Jerry</p>',
        code: 'GL1',
      ),
    ];
    await open(
      tester,
      editing: editTarget(html: '<p>Tom &amp; Jerry</p>'),
      details: const CacheDetails(geocode: 'GC12345', userToken: 'tkn-1'),
    );

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(result, 3);
  });

  testWidgets('an unreadable photo is not added', (tester) async {
    picker.error = const FormatException('bad');
    await open(tester);
    await addPhoto(tester);

    expect(find.byKey(const ValueKey('photo-0')), findsNothing);
    expect(find.text('That photo could not be read.'), findsOneWidget);
  });

  testWidgets('editing a future-dated log can open the picker', (tester) async {
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 9,
        date: DateTime.now().add(const Duration(days: 3)),
        html: '<p>Will be there</p>',
        favorite: false,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('log-date')));
    await tester.pumpAndSettle();

    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets('a 5xx without a site message on an edit is re-read', (
    tester,
  ) async {
    logger.updateError = SearchFailedException(503);
    logger.myLogs = [
      CacheLog(
        type: "Didn't find it",
        author: 'TestCacher',
        date: '2026-12-01',
        text: '<p>TFTC</p>',
        code: 'GL1',
      ),
    ];
    await open(
      tester,
      editing: sampleEdit,
      details: const CacheDetails(geocode: 'GC12345', userToken: 'tkn-1'),
    );

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(result, 3);
  });

  testWidgets('an unknown edit that changed only the date is not saved', (
    tester,
  ) async {
    logger.updateError = TimeoutException('slow');
    logger.myLogs = [
      CacheLog(
        type: "Didn't find it",
        author: 'TestCacher',
        date: '01/12/2026',
        text: '<p>TFTC</p>',
        code: 'GL1',
      ),
    ];
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 3,
        date: DateTime(2026, 12, 2, 12),
        html: '<p>TFTC</p>',
        favorite: false,
      ),
      details: const CacheDetails(geocode: 'GC12345', userToken: 'tkn-1'),
    );

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(result, isNull);
    expect(
      find.textContaining('did not say whether that saved'),
      findsOneWidget,
    );
  });

  testWidgets('an unknown formatting-only edit is not reported as saved', (
    tester,
  ) async {
    logger.updateError = TimeoutException('slow');
    logger.myLogs = [
      CacheLog(
        type: "Didn't find it",
        author: 'TestCacher',
        date: '2026-12-01',
        text: '<p>TFTC</p>',
        code: 'GL1',
      ),
    ];
    await open(
      tester,
      editing: editTarget(html: '<p>TFTC</p>'),
      details: const CacheDetails(geocode: 'GC12345', userToken: 'tkn-1'),
    );
    tester
        .widget<LogEditor>(find.byType(LogEditor))
        .controller
        .document = Document.fromJson([
      {
        'insert': 'TFTC',
        'attributes': {'bold': true},
      },
      {'insert': '\n'},
    ]);
    await tester.pump();

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(result, isNull);
    expect(
      find.textContaining('did not say whether that saved'),
      findsOneWidget,
    );
  });

  testWidgets('system back on an edited log asks to discard', (tester) async {
    await open(tester, editing: editTarget());
    type(tester, ' changed');
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsOneWidget);
  });

  testWidgets('an unknown edit matches the account date format', (
    tester,
  ) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'GB',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    logger.updateError = TimeoutException('slow');
    logger.myLogs = [
      CacheLog(
        type: "Didn't find it",
        author: 'TestCacher',
        date: '12/01/2026',
        text: '<p>TFTC</p>',
        code: 'GL1',
      ),
    ];
    await open(
      tester,
      editing: editTarget(),
      details: const CacheDetails(geocode: 'GC12345', userToken: 'tkn-1'),
      siteDateFormat: 'MM/dd/yyyy',
    );

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(result, 3);
  });

  for (final (name, text) in [('no text', ''), ('only spaces', '   ')]) {
    testWidgets('an edit with $name cannot be saved', (tester) async {
      await open(tester, editing: sampleEdit);
      setText(tester, text);
      await tester.pump();

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(logger.updateCalls, 0);
      expect(result, isNull);
      expect(
        find.text('Add a comment before posting', skipOffstage: false),
        findsOneWidget,
      );
    });
  }

  testWidgets('a favourite find turned into a note sends no favourite', (
    tester,
  ) async {
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 2,
        date: DateTime(2026, 12, 1, 12),
        html: '<p>TFTC</p>',
        favorite: true,
      ),
    );

    await tester.tap(find.text('Write note'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('favorite'), skipOffstage: false),
      findsNothing,
    );

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(logger.updateCalls, 1);
    expect(logger.lastUpdateDraft!.typeId, 4);
    expect(logger.lastUpdateDraft!.favorite, isFalse);
  });

  testWidgets('edit mode never touches the draft store', (tester) async {
    await open(tester, editing: sampleEdit);

    type(tester, ' changed');
    await tester.pump(const Duration(milliseconds: 500));

    expect(store.reads, 0);
    expect(store.writes, 0);
    expect(store.clears, 0);
  });

  testWidgets('turning off an existing favourite asks before discarding', (
    tester,
  ) async {
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 2,
        date: DateTime(2026, 12, 1, 12),
        html: '',
        favorite: true,
      ),
    );
    await reveal(tester, find.byKey(const ValueKey('favorite')));
    await tester.tap(find.byKey(const ValueKey('favorite')));
    await tester.pump();

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('clearing an existing log text asks before discarding', (
    tester,
  ) async {
    await open(
      tester,
      editing: LogEditTarget(
        code: 'GL1',
        typeId: 2,
        date: DateTime(2026, 12, 1, 12),
        html: '<p>TFTC</p>',
        favorite: false,
      ),
    );
    setText(tester, '');
    await tester.pump();

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this log?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('a successful post clears the draft', (tester) async {
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 2,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'TFTC',
      ),
    );
    await open(tester);

    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(store.clears, greaterThanOrEqualTo(1));
    expect(store.saved, isEmpty);
    expect(result, 2);
  });

  testWidgets('the report tile opens the reason sheet', (tester) async {
    await open(tester);
    await openProblems(tester);

    expect(find.text('Pick a reason.'), findsOneWidget);
    for (final label in [
      'Logbook is full',
      'Logbook is wet',
      'Container is damaged',
      'Cache might be missing',
      'Other',
      'Should be archived',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('a preset reason writes the sentence and the row names it', (
    tester,
  ) async {
    await open(tester);
    await pickProblem(tester, 'Logbook is wet');

    expect(
      editorText(tester),
      'This geocacher reported that the logbook is wet.',
    );
    expect(find.text('Change'), findsOneWidget);

    await tester.tap(find.text('Post log'));
    await tester.pumpAndSettle();
    expect(find.text('Report a problem?'), findsOneWidget);
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();

    expect(logger.lastDraft!.typeId, 45);
    expect(result, 45);
  });

  testWidgets('archive posts type 7 and asks about a reviewer', (tester) async {
    await open(tester);
    await pickProblem(tester, 'Should be archived');
    type(tester, 'Abandoned since 2021');
    await tester.pump();

    expect(find.text('Should be archived'), findsOneWidget);

    await tester.tap(find.text('Post log'));
    await tester.pumpAndSettle();
    expect(find.text('Ask for this cache to be reviewed?'), findsOneWidget);
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();

    expect(logger.lastDraft!.typeId, 7);
  });

  testWidgets('other keeps the text somebody wrote', (tester) async {
    await open(tester);
    type(tester, 'Under the bench');
    await tester.pump();

    await pickProblem(tester, 'Other');

    expect(editorText(tester), 'Under the bench');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a preset over a typed text asks, and Cancel changes nothing', (
    tester,
  ) async {
    await open(tester);
    type(tester, 'Under the bench');
    await tester.pump();

    await openProblems(tester);
    await tester.tap(find.text('Logbook is full'));
    await tester.pumpAndSettle();

    expect(
      find.text('This reason will replace your text. Continue?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(editorText(tester), 'Under the bench');
    expect(find.text('Change'), findsNothing);

    await openProblems(tester);
    await tester.tap(find.text('Logbook is full'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(
      editorText(tester),
      'This geocacher reported that the logbook is full.',
    );
  });

  testWidgets('other clears one of our sentences without asking', (
    tester,
  ) async {
    await open(tester);
    await pickProblem(tester, 'Logbook is wet');
    await pickProblem(tester, 'Other');

    expect(editorText(tester), isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Other'), findsOneWidget);
  });

  testWidgets('picking the same reason twice changes nothing', (tester) async {
    await open(tester);
    await pickProblem(tester, 'Logbook is wet');
    setText(
      tester,
      'This geocacher reported that the logbook is wet. Also wet.',
    );
    await tester.pump();

    await openProblems(tester);
    await tester.tap(find.text('Logbook is wet').last);
    await tester.pumpAndSettle();

    expect(
      editorText(tester),
      'This geocacher reported that the logbook is wet. Also wet.',
    );
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('leaving the problem types clears our sentence', (tester) async {
    await open(tester);
    await pickProblem(tester, 'Logbook is wet');

    await tester.tap(tile('Found it'));
    await tester.pumpAndSettle();

    expect(editorText(tester), isEmpty);
    expect(find.text('Change'), findsNothing);
  });

  testWidgets('leaving the problem types keeps a typed text', (tester) async {
    await open(tester);
    type(tester, 'Under the bench');
    await tester.pump();
    await pickProblem(tester, 'Other');

    await tester.tap(tile('Found it'));
    await tester.pumpAndSettle();

    expect(editorText(tester), 'Under the bench');
  });

  testWidgets('the sheet is not offered on an edit', (tester) async {
    await open(
      tester,
      editing: LogEditTarget(
        code: 'L1',
        typeId: 45,
        date: DateTime(2026, 12, 1, 12),
        html: '<p>Wet</p>',
        favorite: false,
      ),
    );

    await tester.tap(tile('Report a problem'));
    await tester.pumpAndSettle();

    expect(find.text('Pick a reason.'), findsNothing);
  });

  testWidgets('the empty box shows the owner hint, then the reviewer hint', (
    tester,
  ) async {
    await open(tester);
    await openProblems(tester);
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Let the cache owner know'), findsOneWidget);

    await pickProblem(tester, 'Should be archived');
    expect(find.textContaining('volunteer reviewer'), findsOneWidget);
    expect(find.textContaining('Let the cache owner know'), findsNothing);
  });

  testWidgets('tapping the folded tile keeps the archive type', (tester) async {
    await open(tester);
    await pickProblem(tester, 'Should be archived');

    await tester.tap(tile('Report a problem'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    type(tester, 'Abandoned since 2021');
    await tester.pump();

    await tester.tap(find.text('Post log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();

    expect(logger.lastDraft!.typeId, 7);
  });

  testWidgets('a restored archive draft keeps its type and reason', (
    tester,
  ) async {
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 7,
        date: DateTime(2026, 12, 1, 12),
        markdown: 'Abandoned since 2021',
        problem: 'archive',
      ),
    );
    await open(tester);

    expect(find.text('Should be archived'), findsOneWidget);
    await tester.tap(find.text('Post log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();

    expect(logger.lastDraft!.typeId, 7);
  });

  testWidgets('a restored reason needs a type the site still offers', (
    tester,
  ) async {
    logger.form = const LogFormInfo(logTypes: [2, 3]);
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 45,
        date: DateTime(2026, 12, 1, 12),
        markdown: 'This geocacher reported that the logbook is wet.',
        problem: 'logWet',
      ),
    );
    await open(tester);

    expect(find.text('Change'), findsNothing);
  });

  testWidgets('the reason row is a button a screen reader can press', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await pickProblem(tester, 'Logbook is wet');

    final node = tester.getSemantics(
      find.bySemanticsLabel('Logbook is wet. Change'),
    );
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    semantics.dispose();
  });

  testWidgets('the sheet marks the reason already picked', (tester) async {
    await open(tester);
    await pickProblem(tester, 'Logbook is wet');
    await openProblems(tester);

    expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
  });

  testWidgets('Change reopens the sheet', (tester) async {
    await open(tester);
    await pickProblem(tester, 'Logbook is wet');

    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();

    expect(find.text('Pick a reason.'), findsOneWidget);
  });

  testWidgets('a restored draft keeps the reason row', (tester) async {
    store.seed(
      'GC12345',
      SavedLogDraft(
        typeId: 45,
        date: DateTime(2026, 12, 1, 12),
        markdown: 'This geocacher reported that the logbook is wet.',
        problem: 'logWet',
      ),
    );
    await open(tester);

    expect(find.text('Logbook is wet'), findsOneWidget);
  });

  testWidgets('the owner types sit under their own label', (tester) async {
    logger.form = const LogFormInfo(logTypes: [2, 3, 4, 45, 46, 5]);
    await open(tester);

    expect(find.text('As the owner'), findsOneWidget);
    expect(find.text('Owner maintenance'), findsOneWidget);
  });

  testWidgets('a normal cache has no owner label', (tester) async {
    await open(tester);

    expect(find.text('As the owner'), findsNothing);
  });

  testWidgets('a wide screen keeps the form at a readable width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1830, 824);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await open(tester);

    final screen = tester.getRect(find.byType(LogCacheScreen));
    final grid = tester.getRect(find.byType(LogTypeGrid));
    final button = tester.getRect(
      find.widgetWithText(FilledButton, 'Post find'),
    );

    expect(grid.width, 528);
    expect(grid.left - screen.left, closeTo(screen.right - grid.right, 1));
    expect(button.width, 528);
    expect(button.left, grid.left);
  });

  testWidgets('two quick close taps pop the form once', (tester) async {
    final observer = _PopObserver();
    store.clearGate = Completer<void>();
    await open(tester, observer: observer);
    final before = observer.pops;

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    store.clearGate!.complete();
    await tester.pumpAndSettle();

    expect(observer.pops - before, 1);
  });

  testWidgets('the log editor scrolls above the keyboard when it opens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await open(tester);
    await tester.tap(find.byType(QuillEditor));
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 620);
    await tester.pumpAndSettle();

    final editor = tester.getRect(find.byType(LogEditor));
    final button = tester.getRect(
      find.widgetWithText(FilledButton, 'Post find'),
    );

    expect(editor.bottom, lessThanOrEqualTo(button.top));
    expect(editor.top, greaterThanOrEqualTo(56));
  });

  testWidgets('the post button stays above the keyboard', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(tester.view.reset);
    await open(tester);

    final button = tester.getRect(
      find.widgetWithText(FilledButton, 'Post find'),
    );

    expect(button.bottom, lessThanOrEqualTo(615));
    expect(button.bottom, greaterThan(0));
  });
}

class _MemoryDraftStore implements LogDraftStore {
  final saved = <String, SavedLogDraft>{};
  final _accounts = <String, String?>{};
  int reads = 0;
  int writes = 0;
  int clears = 0;
  Completer<void>? readGate;
  Completer<void>? clearGate;

  void seed(
    String geocode,
    SavedLogDraft draft, {
    String? account = 'TestCacher',
  }) {
    saved[geocode] = draft;
    _accounts[geocode] = account;
  }

  @override
  Future<SavedLogDraft?> read(String geocode, {String? account}) async {
    reads++;
    final gate = readGate;
    if (gate != null) await gate.future;
    final draft = saved[geocode];
    if (draft == null) return null;
    if (_accounts[geocode] != account) return null;
    return draft;
  }

  @override
  Future<void> write(
    String geocode,
    SavedLogDraft draft, {
    String? account,
  }) async {
    writes++;
    saved[geocode] = draft;
    _accounts[geocode] = account;
  }

  @override
  Future<void> clear(String geocode, {String? account}) async {
    clears++;
    final gate = clearGate;
    if (gate != null) await gate.future;
    saved.remove(geocode);
    _accounts.remove(geocode);
  }

  @override
  Future<void> clearAll() async {
    saved.clear();
    _accounts.clear();
  }
}

class _PopObserver extends NavigatorObserver {
  int pops = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pops++;
  }
}

class _FakePicker implements LogPhotoPicker {
  _FakePicker(this.bytes);

  Uint8List? bytes;
  Object? error;
  LogPhotoSource? lastSource;
  int calls = 0;

  @override
  Future<Uint8List?> pick(LogPhotoSource source) async {
    calls++;
    lastSource = source;
    final error = this.error;
    if (error != null) throw error;
    return bytes;
  }
}
