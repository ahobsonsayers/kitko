import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_details_loader.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/api/geocaching_client.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/api/user_profile.dart';
import 'package:kitko/log/log_cache_screen.dart';
import 'package:kitko/log/log_editor.dart';
import 'package:kitko/map/cache_pin.dart';
import 'package:kitko/map/log_faces.dart';
import 'package:kitko/map/cache_details_view.dart';
import 'package:kitko/log/my_logs_screen.dart';
import 'package:kitko/map/pin_popup.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_details_loader.dart';

const _cache = Cache(
  geocode: 'GC9XKQ1',
  name: 'Riverside Walk',
  typeId: 2,
  typeName: 'Traditional Cache',
  lat: 51.45451,
  lon: -2.58791,
);

const _countedCache = Cache(
  geocode: 'GC9XKQ1',
  name: 'Riverside Walk',
  typeId: 2,
  typeName: 'Traditional Cache',
  lat: 51.45451,
  lon: -2.58791,
  favoritePoints: 12,
);

const _foundCache = Cache(
  geocode: 'GC9XKQ1',
  name: 'Riverside Walk',
  typeId: 2,
  typeName: 'Traditional Cache',
  lat: 51.45451,
  lon: -2.58791,
  userFound: true,
);

const _dnfCache = Cache(
  geocode: 'GC9XKQ1',
  name: 'Riverside Walk',
  typeId: 2,
  typeName: 'Traditional Cache',
  lat: 51.45451,
  lon: -2.58791,
  userDidNotFind: true,
);

const _premiumCache = Cache(
  geocode: 'GC9XKQ2',
  name: 'Members Only',
  typeId: 2,
  typeName: 'Traditional Cache',
  lat: 0,
  lon: 0,
  hasCoordinates: false,
  premiumOnly: true,
);

const _page = CacheDetails(
  geocode: 'GC9XKQ1',
  difficulty: 2,
  terrain: 3.5,
  size: 'Small',
  favoritePoints: 42,
  owner: 'MapFan',
  placedDate: '05/03/2019',
  logCount: 143,
  shortDescriptionHtml: '<p>A quick walk by the river.</p>',
  descriptionHtml: '<p>Riverside <b>walk</b> with three stages.</p>',
  hint: 'Under the bench by the gate',
  attributes: [
    CacheAttribute(
      label: 'Dogs allowed',
      iconUrl: 'https://example.test/dogs.png',
    ),
  ],
  waypoints: [
    CacheWaypoint(
      name: 'Parking',
      type: 'Parking Area',
      coordinatesText: 'N 51° 27.100 W 002° 35.200',
      lat: 51.451667,
      lon: -2.586667,
      note: 'Free on Sundays',
    ),
  ],
  trackables: [
    CacheTrackable(
      name: 'Blue Bug',
      code: 'TB1ABC',
      url: 'https://www.geocaching.com/track/details.aspx?tracker=TB1ABC',
    ),
  ],
  galleryGuid: 'gal-9',
  galleryCount: 2,
);

const _photos = [
  CacheImage(url: 'https://example.test/1.jpg', caption: 'One'),
  CacheImage(url: 'https://example.test/2.jpg', caption: 'Two'),
];

List<CacheLog> _makeLogs(int count) => List.generate(
  count,
  (i) => CacheLog(
    type: 'Found it',
    author: 'Finder${i + 1}',
    date: '05/03/2026',
    text: 'Nice walk',
  ),
);

/// Newest first, [found] finds then [dnf] did-not-finds.
List<CacheLog> _mixLogs(int found, int dnf) => [
  for (var i = 0; i < found; i++)
    CacheLog(
      type: 'Found it',
      author: 'Finder$i',
      date: '05/03/2026',
      text: '',
    ),
  for (var i = 0; i < dnf; i++)
    CacheLog(
      type: "Didn't find it",
      author: 'Searcher$i',
      date: '05/03/2026',
      text: '',
    ),
];

/// A name that wraps to two lines at any text scale, so the peek's content is
/// at its tallest.
const _longName = Cache(
  geocode: 'GC9XKQ2',
  name: 'The Old Mill by the Riverside with a Very Long Name Indeed',
  typeId: 2,
  typeName: 'Traditional Cache',
  lat: 51.45451,
  lon: -2.58791,
);

/// A phone-sized body. On a tall screen the card's midpoint sits far above
/// the peek, which is where the swipe used to fail.
const _phone = Size(412, 915);

TextStyle? _spanStyle(InlineSpan span, String text) {
  if (span is! TextSpan) return null;
  if (span.text?.contains(text) ?? false) return span.style;
  for (final child in span.children ?? const <InlineSpan>[]) {
    final style = _spanStyle(child, text);
    if (style != null) return style;
  }
  return null;
}

TextStyle? _cardTextStyle(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.textContaining(text, findRichText: true),
  );
  return _spanStyle(paragraph.text, text);
}

double? _cardTextFontSize(WidgetTester tester, String text) =>
    _cardTextStyle(tester, text)?.fontSize;

Color? _cardTextColor(WidgetTester tester, String text) =>
    _cardTextStyle(tester, text)?.color;

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final light = la > lb ? la : lb;
  final dark = la > lb ? lb : la;
  return (light + 0.05) / (dark + 0.05);
}

void main() {
  var closed = false;

  setUp(() => SharedPreferences.setMockInitialValues({}));
  final extents = <double>[];

  Future<void> pumpCard(
    WidgetTester tester, {
    Cache cache = _cache,
    TextScaler textScaler = TextScaler.noScaling,
    CacheDetailsLoader? loader,
    VoidCallback? onSessionExpired,
    Future<bool> Function(Uri url)? openUrl,
    ValueChanged<int>? onLogged,
    Size size = _phone,
    bool settle = true,
    ThemeData? theme,
  }) async {
    closed = false;
    extents.clear();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          FlutterQuillLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: Scaffold(
          body: NotificationListener<DraggableScrollableNotification>(
            onNotification: (notification) {
              extents.add(notification.extent);
              return false;
            },
            child: PinPopup(
              cache: cache,
              distanceMeters: 523,
              onClose: () => closed = true,
              loader: loader,
              onSessionExpired: onSessionExpired,
              openUrl: openUrl,
              onLogged: onLogged,
            ),
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    }
  }

  Future<void> expand(WidgetTester tester) async {
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -400),
      2500,
    );
    await tester.pumpAndSettle();
  }

  Future<void> collapse(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  /// Drags the card by [dy] in 10 px steps: a device sends many small moves,
  /// and one large jump hides what the sheet does mid-drag.
  Future<void> dragCard(WidgetTester tester, double dy) async {
    final step = Offset(0, dy.isNegative ? -10 : 10);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text(_cache.name)),
    );
    for (var moved = 0.0; moved < dy.abs(); moved += 10) {
      await gesture.moveBy(step);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// Collects what the app puts on the clipboard, so a copy can be asserted.
  List<String> captureClipboard(WidgetTester tester) {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return copied;
  }

  /// The glyph a copy button shows: the tick after a copy, the copy icon once
  /// it clears.
  Finder actionIcon(String id, IconData icon) => find.descendant(
    of: find.byKey(ValueKey('copy-$id')),
    matching: find.byIcon(icon),
  );

  /// Pumps the card with an openUrl that records every link it is given.
  Future<List<Uri>> pumpCardOpening(
    WidgetTester tester, {
    bool opens = true,
  }) async {
    final urls = <Uri>[];
    await pumpCard(
      tester,
      loader: FakeDetailsLoader(page: _page),
      openUrl: (url) async {
        urls.add(url);
        return opens;
      },
    );
    return urls;
  }

  Future<void> pumpLockedCard(
    WidgetTester tester, {
    Future<bool> Function(Uri url)? openUrl,
    TextScaler textScaler = TextScaler.noScaling,
  }) async {
    final loader = _CardLogger()..pageError = PremiumOnlyException();
    await pumpCard(
      tester,
      cache: _premiumCache,
      loader: loader,
      openUrl: openUrl,
      textScaler: textScaler,
    );
    await expand(tester);
  }

  // The details rows exist only while the card is expanded. The sheet's own
  // extent says where it came to rest; content presence is not the test,
  // because the body's rows are built even when scrolled out of view.
  bool isExpanded() => extents.isNotEmpty && extents.last > 0.5;
  bool isOpen() => find.text(_cache.name).evaluate().isNotEmpty;

  Future<void> selectText(WidgetTester tester, Finder text) async {
    final rect = tester.getRect(text);
    // Press the first glyphs: the rich text spans the full width and its
    // centre can be blank.
    await tester.longPressAt(rect.topLeft + const Offset(12, 8));
    await tester.pumpAndSettle();
  }

  CacheDetails longDescription() => CacheDetails(
    geocode: _page.geocode,
    descriptionHtml: [
      for (var i = 0; i < 20; i++)
        '<p>Paragraph $i says enough to wrap on a phone.</p>',
    ].join(),
  );

  bool menuShown(WidgetTester tester) {
    final copy = find.text('Copy');
    if (copy.evaluate().isEmpty) return false;
    final ignore = tester.widget<IgnorePointer>(
      find.ancestor(of: copy, matching: find.byType(IgnorePointer)).first,
    );
    return !ignore.ignoring;
  }

  testWidgets('a slow swipe to the top of the screen expands the card', (
    tester,
  ) async {
    await pumpCard(tester);

    await dragCard(tester, -700);

    expect(isExpanded(), isTrue);
    expect(isOpen(), isTrue);
    expect(closed, isFalse);
  });

  testWidgets('a short swipe up expands the card', (tester) async {
    await pumpCard(tester);

    await dragCard(tester, -10);

    expect(isExpanded(), isTrue);
    expect(closed, isFalse);
  });

  testWidgets('a small swipe down at the peek leaves the card at the peek', (
    tester,
  ) async {
    await pumpCard(tester);

    await dragCard(tester, 40);

    expect(isOpen(), isTrue);
    expect(isExpanded(), isFalse);
    expect(closed, isFalse);
  });

  testWidgets('a touch that barely moves does not expand the card', (
    tester,
  ) async {
    await pumpCard(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(_cache.name)),
    );
    await gesture.moveBy(const Offset(0, -2));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(isExpanded(), isFalse);
    expect(isOpen(), isTrue);
    expect(closed, isFalse);
  });

  testWidgets('the opening card never lifts off the bottom edge', (
    tester,
  ) async {
    await pumpCard(tester, settle: false);

    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
      final slide = tester
          .widgetList<SlideTransition>(find.byType(SlideTransition))
          .last;
      expect(slide.position.value.dy, greaterThanOrEqualTo(0));
    }
    await tester.pumpAndSettle();
  });

  testWidgets('the close button slides an expanded card fully away', (
    tester,
  ) async {
    await pumpCard(tester);
    await expand(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(closed, isFalse);
    final slide = tester.widget<SlideTransition>(
      find.byKey(const ValueKey('pin-card-slide')),
    );
    expect(slide.position.value.dy, greaterThan(0.5));

    await tester.pump(const Duration(milliseconds: 50));
    expect(closed, isTrue);
  });

  testWidgets('closing still finishes if reduced motion turns on mid-close', (
    tester,
  ) async {
    await pumpCard(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    expect(closed, isFalse);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();

    expect(closed, isTrue);
  });

  testWidgets('closing skips the slide when animations are off', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpCard(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();

    expect(closed, isTrue);
  });

  testWidgets('the close button slides the card away before closing', (
    tester,
  ) async {
    await pumpCard(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pump(const Duration(milliseconds: 60));

    expect(closed, isFalse, reason: 'the card is still sliding out');

    await tester.pump(const Duration(milliseconds: 350));

    expect(closed, isTrue);
  });

  testWidgets('a swipe down past the peek closes the card', (tester) async {
    await pumpCard(tester);

    await dragCard(tester, 120);

    expect(closed, isTrue);
  });

  testWidgets('a 90 px swipe down closes the card before it reaches zero', (
    tester,
  ) async {
    await pumpCard(tester);

    await dragCard(tester, 90);

    expect(closed, isTrue);
  });

  testWidgets('a short swipe down collapses, a second one closes', (
    tester,
  ) async {
    await pumpCard(tester);
    await dragCard(tester, -700);
    expect(isExpanded(), isTrue);

    await dragCard(tester, 60);

    expect(isExpanded(), isFalse);
    expect(isOpen(), isTrue);
    expect(closed, isFalse);

    await dragCard(tester, 120);

    expect(closed, isTrue);
  });

  testWidgets('the drag handle is visible in dark theme', (tester) async {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF388E3C),
      brightness: Brightness.dark,
    );
    await pumpCard(
      tester,
      theme: ThemeData(colorScheme: scheme, brightness: Brightness.dark),
    );

    final handle = tester.widget<Container>(
      find.byKey(const ValueKey('pin-drag-handle')),
    );
    final decoration = handle.decoration! as BoxDecoration;
    expect(decoration.color, scheme.onSurfaceVariant.withValues(alpha: 0.45));
  });

  testWidgets('the header carries close and no expand button', (tester) async {
    await pumpCard(tester);

    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.byTooltip('Expand'), findsNothing);
    expect(find.byTooltip('Collapse'), findsNothing);
  });

  testWidgets('a drag expands and collapses the card', (tester) async {
    await pumpCard(tester);

    await expand(tester);
    expect(isExpanded(), isTrue);

    await collapse(tester);
    expect(isExpanded(), isFalse);
    expect(isOpen(), isTrue);
  });

  testWidgets('expanding reveals the details with a fade and rise', (
    tester,
  ) async {
    await pumpCard(tester);
    await expand(tester);

    final reveal = find.byKey(const ValueKey('pin-details-reveal'));
    expect(reveal, findsOneWidget);
    final opacity = tester.widget<Opacity>(
      find.descendant(of: reveal, matching: find.byType(Opacity)).first,
    );
    expect(opacity.opacity, 1);
  });

  testWidgets('the details reveal skips animation when animations are off', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpCard(tester);
    await expand(tester);

    final reveal = find.byKey(const ValueKey('pin-details-reveal'));
    final builder = tester.widget<TweenAnimationBuilder<double>>(reveal);
    expect(builder.duration, Duration.zero);
    final opacity = tester.widget<Opacity>(
      find.descendant(of: reveal, matching: find.byType(Opacity)).first,
    );
    expect(opacity.opacity, 1);
  });

  testWidgets('a downward drag stops the card rising', (tester) async {
    await pumpCard(tester);

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -400),
      3000,
    );
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    final before = extents.length;
    await tester.pumpAndSettle();

    final after = extents.sublist(before);
    for (var i = 1; i < after.length; i++) {
      expect(
        after[i],
        lessThanOrEqualTo(after[i - 1] + 0.001),
        reason: 'the card rose again after the collapse tap',
      );
    }
    expect(isExpanded(), isFalse);
    expect(isOpen(), isTrue);
  });

  testWidgets('a tiny swipe down from expanded leaves it expanded', (
    tester,
  ) async {
    await pumpCard(tester);
    await dragCard(tester, -700);
    expect(isExpanded(), isTrue);

    await dragCard(tester, 20);

    expect(isExpanded(), isTrue);
    expect(closed, isFalse);
  });

  testWidgets('a fast flick down from expanded returns to the peek', (
    tester,
  ) async {
    await pumpCard(tester);
    await dragCard(tester, -700);
    expect(isExpanded(), isTrue);

    await tester.fling(find.text(_cache.name), const Offset(0, 100), 2000);
    await tester.pumpAndSettle();

    expect(isExpanded(), isFalse);
    expect(isOpen(), isTrue);
    expect(closed, isFalse);
  });

  testWidgets('a fast flick up expands the card', (tester) async {
    await pumpCard(tester);

    await tester.fling(find.text(_cache.name), const Offset(0, -100), 2000);
    await tester.pumpAndSettle();

    expect(isExpanded(), isTrue);
    expect(closed, isFalse);
  });

  for (final scale in [1.0, 1.3, 1.5, 2.0]) {
    testWidgets('the peek fits its content at text scale $scale', (
      tester,
    ) async {
      await pumpCard(
        tester,
        cache: _longName,
        textScaler: TextScaler.linear(scale),
      );

      final peek = tester.getRect(find.byType(CustomScrollView));
      final distance = tester.getRect(find.text('523 m'));
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;

      expect(distance.bottom, lessThanOrEqualTo(peek.bottom));
      expect(distance.right, lessThanOrEqualTo(peek.right));
      expect(scroll.maxScrollExtent, 0);
    });
  }

  testWidgets('the peek ends 8 dp under the type row', (tester) async {
    await pumpCard(tester);

    final peek = tester.getRect(find.byType(CustomScrollView));
    final row = tester.getRect(find.byKey(const ValueKey('peek-type-row')));

    expect(
      peek.bottom - row.bottom,
      closeTo(8, 0.5),
      reason: 'the sheet is measured from the same gap it renders',
    );
  });

  testWidgets('the distance shares the type line, to its right', (
    tester,
  ) async {
    await pumpCard(tester);

    final distance = tester.widget<Text>(find.text('523 m'));
    final theme = Theme.of(tester.element(find.text('523 m')));
    final type = tester.getRect(find.text('Traditional Cache'));
    final shown = tester.getRect(find.text('523 m'));

    expect(distance.style?.color, theme.colorScheme.onSurfaceVariant);
    expect(
      distance.style?.fontSize,
      theme.textTheme.labelLarge?.fontSize,
      reason: 'the distance reads with the row, not under it',
    );
    expect(
      shown.center.dy,
      closeTo(type.center.dy, 2),
      reason: 'one row with the type, so the peek stays short',
    );
    expect(shown.left, greaterThan(type.right));
  });

  testWidgets('tapping a pin starts loading the card at the peek', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page, logs: _mixLogs(8, 2));
    await pumpCard(tester, loader: loader);

    expect(loader.pageCalls, 1);
    expect(loader.logCalls, 1);
    expect(loader.galleryCalls, 1);
    expect(loader.geocodes, ['GC9XKQ1'], reason: 'the card asks for its pin');
    expect(find.byKey(const ValueKey('details-loading')), findsNothing);
  });

  testWidgets('a cached card opens at once while the refresh runs', (
    tester,
  ) async {
    final gate = Completer<void>();
    final loader = FakeDetailsLoader(
      page: _page,
      logs: _makeLogs(10),
      gallery: _photos,
    )..pageGate = gate;
    loader.seedCache(page: _page, logs: _makeLogs(10), gallery: _photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('MapFan'), findsOneWidget);
    expect(find.byKey(const ValueKey('details-loading')), findsNothing);
    expect(find.byKey(const ValueKey('logs-loading')), findsNothing);
    expect(find.byKey(const ValueKey('gallery-loading')), findsNothing);

    loader.page = const CacheDetails(geocode: 'GC9XKQ1', owner: 'FreshOwner');
    gate.complete();
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('FreshOwner'));
    expect(find.text('FreshOwner'), findsOneWidget);
  });

  testWidgets('a failed background refresh keeps the cached card silent', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: _page,
      logs: _makeLogs(5),
      gallery: _photos,
    )..pageError = CacheDetailsException('offline');
    loader.seedCache(page: _page, logs: _makeLogs(5), gallery: _photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('MapFan'), findsOneWidget);
    expect(find.byKey(const ValueKey('details-error')), findsNothing);
    expect(find.byKey(const ValueKey('logs-error')), findsNothing);
    expect(find.byKey(const ValueKey('photos-error')), findsNothing);
  });

  testWidgets(
    'a background session expiry keeps the cached card and no sign-in',
    (tester) async {
      var expired = false;
      final loader = FakeDetailsLoader(page: _page)
        ..pageError = SessionExpiredException();
      loader.seedCache(page: _page);
      await pumpCard(
        tester,
        loader: loader,
        onSessionExpired: () => expired = true,
      );
      await expand(tester);

      expect(expired, isFalse);
      expect(find.text('MapFan'), findsOneWidget);
    },
  );

  testWidgets('a background 404 replaces the cached card with the error', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page)
      ..pageError = CacheGoneException('GC9XKQ1');
    loader.seedCache(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.byKey(const ValueKey('details-error')), findsOneWidget);
    expect(find.text('No cache with code GC9XKQ1'), findsOneWidget);
    expect(find.byKey(const ValueKey('description')), findsNothing);
  });

  testWidgets('a background lock replaces the cached card with the notice', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page)
      ..pageError = PremiumOnlyException();
    loader.seedCache(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.byKey(const ValueKey('premium-notice')), findsOneWidget);
    expect(find.byKey(const ValueKey('description')), findsNothing);
  });

  testWidgets('a background section failure keeps cached logs and photos', (
    tester,
  ) async {
    final loader =
        FakeDetailsLoader(page: _page, logs: _makeLogs(5), gallery: _photos)
          ..logsError = CacheDetailsException('offline logs')
          ..galleryError = CacheDetailsException('offline photos');
    loader.seedCache(page: _page, logs: _makeLogs(5), gallery: _photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('log-0')));
    expect(find.byKey(const ValueKey('log-0')), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey('photos')));
    expect(find.byKey(const ValueKey('photo-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('logs-error')), findsNothing);
    expect(find.byKey(const ValueKey('photos-error')), findsNothing);
  });

  testWidgets('a failed gallery offers Retry and loads photos', (tester) async {
    final loader = FakeDetailsLoader(page: _page)
      ..galleryError = Exception('Gallery failed');
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('photos-error')));
    expect(find.byKey(const ValueKey('photos-error')), findsOneWidget);
    final retry = find.descendant(
      of: find.byKey(const ValueKey('photos-error')),
      matching: find.text('Retry'),
    );
    expect(retry, findsOneWidget);

    loader
      ..galleryError = null
      ..gallery = _photos;
    await tapVisible(tester, retry);

    await scrollTo(tester, find.byKey(const ValueKey('photos')));
    expect(find.byKey(const ValueKey('photos-error')), findsNothing);
    expect(find.byKey(const ValueKey('photo-0')), findsOneWidget);
  });

  testWidgets('each card open refreshes once', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    expect(loader.pageCalls, 1);

    await expand(tester);
    await collapse(tester);
    await expand(tester);
    expect(loader.pageCalls, 1);

    await tester.pumpWidget(const SizedBox());
    await pumpCard(tester, loader: loader);
    expect(loader.pageCalls, 2);
  });

  testWidgets('the distance sits at the card\'s right edge', (tester) async {
    await pumpCard(tester);

    final card = tester.getRect(find.byType(CustomScrollView));
    final distance = tester.getRect(find.text('523 m'));

    expect(card.right - distance.right, 16);
  });

  testWidgets('the type reads once, in the header', (tester) async {
    await pumpCard(tester, loader: FakeDetailsLoader(page: _page));
    await expand(tester);

    expect(find.text('Traditional Cache'), findsOneWidget);
    expect(find.text('Type'), findsNothing);
  });

  testWidgets('the type help explains the type from the peek', (tester) async {
    await pumpCard(tester);

    expect(find.text(_cache.typeDescription), findsNothing);
    await tester.tap(find.byKey(const ValueKey('type-help')));
    await tester.pumpAndSettle();

    expect(find.text('Cache type'), findsOneWidget);
    expect(find.text(_cache.typeDescription), findsOneWidget);
  });

  testWidgets('the copy button sits beside the value it copies', (
    tester,
  ) async {
    await pumpCard(tester, loader: FakeDetailsLoader(page: _page));
    await expand(tester);

    final chip = tester.getRect(find.byKey(const ValueKey('open-code')));
    final copy = tester.getRect(find.byKey(const ValueKey('copy-code')));
    final card = tester.getRect(find.byType(CustomScrollView));

    expect(copy.left - chip.right, lessThanOrEqualTo(8));
    expect(copy.right, lessThanOrEqualTo(card.right));
  });

  testWidgets('a value pill opens its destination', (tester) async {
    const cases = [
      ('open-code', 'https://www.geocaching.com/geocache/GC9XKQ1'),
      (
        'open-coordinates',
        'geo:51.45451,-2.58791?q=51.45451,-2.58791(Riverside%20Walk)',
      ),
    ];
    for (final (key, url) in cases) {
      final urls = await pumpCardOpening(tester);
      await expand(tester);

      await tapVisible(tester, find.byKey(ValueKey(key)));

      expect(urls.single.toString(), url, reason: key);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a copy button copies its own value', (tester) async {
    const cases = [
      ('code', 'GC9XKQ1', 'Code copied'),
      ('coordinates', 'N 51° 27.271 W 002° 35.275', 'Coordinates copied'),
    ];
    for (final (id, value, message) in cases) {
      final copied = captureClipboard(tester);
      final urls = await pumpCardOpening(tester);
      await expand(tester);

      await tapVisible(tester, find.byKey(ValueKey('copy-$id')));

      expect(copied.single, value, reason: id);
      expect(find.text(message), findsOneWidget, reason: id);
      expect(actionIcon(id, Icons.check), findsOneWidget, reason: id);
      expect(urls, isEmpty, reason: id);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the copy tick goes away again', (tester) async {
    captureClipboard(tester);
    await pumpCardOpening(tester);
    await expand(tester);

    await tapVisible(tester, find.byKey(const ValueKey('copy-code')));
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pumpAndSettle();

    expect(actionIcon('code', Icons.copy), findsOneWidget);
  });

  for (final (key, text) in [
    ('code-row', 'Code'),
    ('waypoint-0-Parking', 'Parking'),
  ]) {
    testWidgets('$key is not a tap target', (tester) async {
      final urls = await pumpCardOpening(tester);
      await expand(tester);

      await tapVisible(
        tester,
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.text(text),
        ),
      );

      expect(urls, isEmpty);
    });
  }

  testWidgets('a missing map app says so', (tester) async {
    await pumpCardOpening(tester, opens: false);
    await expand(tester);

    await tapVisible(tester, find.byKey(const ValueKey('open-coordinates')));

    expect(find.text('No map app found'), findsOneWidget);
  });

  testWidgets('the two rows stay in step as one block', (tester) async {
    await pumpCard(tester, loader: FakeDetailsLoader(page: _page));
    await expand(tester);

    final code = tester.getSize(find.byKey(const ValueKey('code-row')));
    final coordinates = tester.getSize(
      find.byKey(const ValueKey('coordinates-row')),
    );

    expect(code.height, coordinates.height);
    expect(code.height, lessThanOrEqualTo(80));
  });

  testWidgets('the rows name where they go', (tester) async {
    await pumpCard(tester, loader: FakeDetailsLoader(page: _page));
    await expand(tester);

    expect(find.byTooltip('Open on geocaching.com'), findsOneWidget);
    expect(find.byTooltip('Copy code'), findsOneWidget);
    expect(find.byTooltip('Open in a map app'), findsWidgets);
    expect(find.byTooltip('Copy coordinates'), findsOneWidget);
    expect(find.byTooltip('Copy waypoint coordinates'), findsOneWidget);
  });

  testWidgets('the rows hold at double text scale', (tester) async {
    await pumpCard(
      tester,
      loader: FakeDetailsLoader(page: _page),
      textScaler: const TextScaler.linear(2),
      size: const Size(360, 915),
    );
    await expand(tester);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('code-row')), findsOneWidget);
    expect(find.byKey(const ValueKey('coordinates-row')), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('open-waypoint-0')));

    expect(tester.takeException(), isNull);
  });

  testWidgets('sections are separated by hairlines', (tester) async {
    final loader = FakeDetailsLoader(
      page: _page,
      logs: _makeLogs(10),
      gallery: _photos,
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    final dividers = find.byKey(const ValueKey('section-divider'));
    expect(dividers, findsWidgets);
    final first = tester.getRect(dividers.first);
    final description = tester.getRect(find.text('Description'));
    expect(first.bottom, lessThan(description.top));
    expect(description.top - first.bottom, 16);
  });

  testWidgets('the photos header counts the gallery', (tester) async {
    final loader = FakeDetailsLoader(page: _page, gallery: _photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('photos')));

    expect(find.text('Photos · 2', findRichText: true), findsOneWidget);
  });

  testWidgets('photos are a grid of six with a count on the last', (
    tester,
  ) async {
    final photos = List.generate(
      10,
      (i) => CacheImage(url: 'https://example.test/$i.jpg'),
    );
    final loader = FakeDetailsLoader(page: _page, gallery: photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('photos')));

    expect(find.byKey(const ValueKey('photo-6')), findsNothing);
    expect(find.byKey(const ValueKey('photo-5')), findsOneWidget);
    expect(find.text('+4'), findsOneWidget);
  });

  testWidgets('the sixth tile opens the viewer at its own index', (
    tester,
  ) async {
    final photos = List.generate(
      10,
      (i) => CacheImage(url: 'https://example.test/$i.jpg'),
    );
    final loader = FakeDetailsLoader(page: _page, gallery: photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('photo-5')));

    await tester.tap(find.byKey(const ValueKey('photo-5')));
    await tester.pumpAndSettle();

    expect(find.text('6 / 10'), findsOneWidget);
  });

  testWidgets('one photo spans the row, two share it', (tester) async {
    for (final (count, columns) in [(1, 1), (2, 2), (3, 3)]) {
      final photos = List.generate(
        count,
        (i) => CacheImage(url: 'https://example.test/$i.jpg'),
      );
      await pumpCard(
        tester,
        loader: FakeDetailsLoader(page: _page, gallery: photos),
      );
      await expand(tester);
      await scrollTo(tester, find.byKey(const ValueKey('photos')));

      final first = tester.getRect(find.byKey(const ValueKey('photo-0')));
      final card = tester.getRect(find.byType(CustomScrollView));
      final expected = (card.width - 32 - 8 * (columns - 1)) / columns;
      expect(first.width, closeTo(expected, 0.5), reason: '$count photos');
      if (count == 1) {
        expect(
          first.height,
          lessThan(first.width),
          reason: 'a lone photo is not 380 dp tall',
        );
      } else {
        expect(first.height, closeTo(first.width, 0.5));
        expect(
          tester.getRect(find.byKey(const ValueKey('photo-1'))).top,
          first.top,
          reason: 'two photos share the row',
        );
      }
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      // Drop the tree: a same-shaped widget would keep the old gallery state.
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the plus count is spelled out for a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final photos = List.generate(
      10,
      (i) => CacheImage(url: 'https://example.test/$i.jpg'),
    );
    final loader = FakeDetailsLoader(page: _page, gallery: photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('photo-5')));

    expect(
      tester.getSemantics(find.byKey(const ValueKey('photo-5'))).label,
      'Photo 6, 4 more',
    );
    handle.dispose();
  });

  testWidgets('a photo tile decodes at the width it is drawn', (tester) async {
    final loader = FakeDetailsLoader(page: _page, gallery: _photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('photo-0')));

    final image = tester.widget<CachedNetworkImage>(
      find.descendant(
        of: find.byKey(const ValueKey('photo-0')),
        matching: find.byType(CachedNetworkImage),
      ),
    );
    // Two photos share the phone body: (412 - 32 - 8) / 2, rounded, at dpr 1.
    expect(image.memCacheWidth, 186);
    expect(
      image.imageUrl,
      'https://example.test/1.jpg',
      reason: 'the grid shows the picture, not the site thumbnail',
    );
  });

  testWidgets('the handle and close stay while the details scroll', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(10));
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await tester.pumpAndSettle();

    // The header stays pinned over the scrolled body.
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.text(_cache.name), findsOneWidget);

    // A scrolled list owns the drag, so the card is collapsed from its top.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 800));
    await tester.pumpAndSettle();
    await collapse(tester);

    expect(isExpanded(), isFalse);
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      0,
      reason: 'the peek must show the type and distance again',
    );
  });

  testWidgets('facts are shown in words', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('Difficulty'), findsOneWidget);
    expect(find.text('2.0'), findsOneWidget);
    expect(find.text('Terrain'), findsOneWidget);
    expect(find.text('3.5'), findsOneWidget);
    expect(find.text('Size'), findsOneWidget);
    expect(find.text('Small'), findsOneWidget);
    expect(find.text('Favourites'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('MapFan'), findsOneWidget);
    expect(find.text('Placed'), findsOneWidget);
    expect(find.text('05/03/2019'), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.gauge), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.heart), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('facts form two equal columns at text scale $scale', (
      tester,
    ) async {
      final loader = FakeDetailsLoader(
        page: const CacheDetails(
          geocode: 'GC9XKQ1',
          difficulty: 2,
          terrain: 3.5,
          size: 'A very large container indeed',
          favoritePoints: 1234,
          owner: 'A Rather Long Owner Name That Will Not Fit In Half A Row',
          placedDate: '05/03/2019',
        ),
      );
      await pumpCard(
        tester,
        loader: loader,
        textScaler: TextScaler.linear(scale),
      );
      await expand(tester);

      Rect fact(String label) =>
          tester.getRect(find.byKey(ValueKey('fact-$label')));

      expect(fact('Size').width, fact('Owner').width);
      expect(fact('Favourites').top, fact('Size').top);
      expect(fact('Difficulty').top, greaterThan(fact('Size').top));
      expect(fact('Terrain').top, fact('Difficulty').top);
      expect(fact('Owner').top, greaterThan(fact('Difficulty').top));
      expect(fact('Placed').top, fact('Owner').top);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, page, shown, hidden) in [
    ('the page favourite count wins', _page, '42', '12'),
    (
      'favourites fall back to the search result',
      const CacheDetails(
        geocode: 'GC9XKQ1',
        difficulty: 2,
        terrain: 3.5,
        size: 'Small',
        owner: 'MapFan',
        placedDate: '05/03/2019',
      ),
      '12',
      '42',
    ),
  ]) {
    testWidgets(name, (tester) async {
      final loader = FakeDetailsLoader(page: page);
      await pumpCard(tester, cache: _countedCache, loader: loader);
      await expand(tester);

      expect(find.text('Favourites'), findsOneWidget);
      expect(find.text(shown), findsOneWidget);
      expect(find.text(hidden), findsNothing);
    });
  }

  testWidgets('a missing fact keeps its column', (tester) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        difficulty: 2,
        terrain: 3.5,
        placedDate: '05/03/2019',
      ),
    );
    await pumpCard(tester, cache: _countedCache, loader: loader);
    await expand(tester);

    Rect fact(String label) =>
        tester.getRect(find.byKey(ValueKey('fact-$label')));

    expect(find.byKey(const ValueKey('fact-Size')), findsNothing);
    expect(find.byKey(const ValueKey('fact-Owner')), findsNothing);
    expect(fact('Favourites').left, fact('Terrain').left);
    expect(fact('Placed').left, fact('Terrain').left);
    expect(fact('Difficulty').left, lessThan(fact('Favourites').left));
  });

  testWidgets('a pair with both facts missing leaves no row', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    expect(find.byKey(const ValueKey('fact-row-owner')), findsOneWidget);

    final sparse = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GCSPARSE',
        difficulty: 2,
        terrain: 3.5,
        size: 'Small',
      ),
    );
    // A new code rebuilds the card instead of reusing the first page.
    const sparseCache = Cache(
      geocode: 'GCSPARSE',
      name: 'Sparse Walk',
      typeId: 2,
      typeName: 'Traditional Cache',
      lat: 51.45451,
      lon: -2.58791,
    );
    await pumpCard(tester, cache: sparseCache, loader: sparse);
    await expand(tester);

    expect(find.byKey(const ValueKey('fact-row-owner')), findsNothing);
    expect(find.byKey(const ValueKey('fact-row-difficulty')), findsOneWidget);
  });

  testWidgets('a found cache says so under the title', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, cache: _foundCache, loader: loader);
    await expand(tester);

    expect(find.text('You found this'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('found-marker')),
        matching: find.byIcon(PhosphorIconsFill.smiley),
      ),
      findsOneWidget,
    );
    final marker = find.byKey(const ValueKey('found-marker'));
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: marker,
              matching: find.byIcon(PhosphorIconsFill.smiley),
            ),
          )
          .color,
      foundChipTextColor,
    );
    final fill =
        (tester
                    .widget<Container>(
                      find
                          .descendant(
                            of: marker,
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration)
            .color!;
    expect(
      fill,
      Color.alphaBlend(
        foundFaceColor.withValues(alpha: 0.12),
        Theme.of(tester.element(marker)).colorScheme.surface,
      ),
      reason: 'a 12% tint over the surface, the same weight as the DNF chip',
    );
    expect(fill.g, greaterThan(fill.r), reason: 'the chip fill is green');
  });

  testWidgets('the found marker stays readable in dark theme', (tester) async {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF388E3C),
      brightness: Brightness.dark,
    );
    await pumpCard(
      tester,
      cache: _foundCache,
      loader: FakeDetailsLoader(page: _page),
      theme: ThemeData(colorScheme: scheme, brightness: Brightness.dark),
    );
    await expand(tester);

    final marker = find.byKey(const ValueKey('found-marker'));
    final text = tester.widget<Text>(
      find.descendant(of: marker, matching: find.text('You found this')),
    );
    expect(text.style?.color, scheme.primary);
  });

  testWidgets('a DNF cache says so under the title', (tester) async {
    await pumpCard(
      tester,
      cache: _dnfCache,
      loader: FakeDetailsLoader(page: _page),
    );
    await expand(tester);

    expect(find.text('You did not find this'), findsOneWidget);
    final marker = find.byKey(const ValueKey('dnf-marker'));
    final chip = tester.widget<Container>(
      find.descendant(of: marker, matching: find.byType(Container)).first,
    );
    final scheme = Theme.of(tester.element(marker)).colorScheme;
    final fill = (chip.decoration as BoxDecoration).color!;
    // The same weight as the found chip: a 12% tint over the surface.
    expect(
      fill,
      Color.alphaBlend(dnfFaceColor.withValues(alpha: 0.12), scheme.surface),
    );
    expect(fill.r, greaterThan(fill.g), reason: 'the chip fill is red');
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: marker,
              matching: find.byIcon(PhosphorIconsFill.smileySad),
            ),
          )
          .color,
      scheme.onErrorContainer,
    );
  });

  testWidgets('a cache found after a DNF shows only the find', (tester) async {
    const both = Cache(
      geocode: 'GC9XKQ1',
      name: 'Riverside Walk',
      typeId: 2,
      typeName: 'Traditional Cache',
      lat: 51.45451,
      lon: -2.58791,
      userFound: true,
      userDidNotFind: true,
    );
    await pumpCard(
      tester,
      cache: both,
      loader: FakeDetailsLoader(page: _page),
    );
    await expand(tester);

    expect(find.text('You found this'), findsOneWidget);
    expect(find.text('You did not find this'), findsNothing);
  });

  for (final (cache, icon, color) in [
    (_foundCache, PhosphorIconsFill.smiley, foundFaceColor),
    (_dnfCache, PhosphorIconsFill.smileySad, dnfFaceColor),
  ]) {
    testWidgets('the peek row marks a ${cache.userFound ? 'found' : 'DNF'} '
        'cache without expanding', (tester) async {
      await pumpCard(tester, cache: cache);

      expect(find.byType(StatusFace), findsOneWidget);
      expect(tester.widget<Icon>(find.byIcon(icon)).color, color);
    });
  }

  testWidgets('a disabled cache warns under the title', (tester) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(geocode: 'GC9XKQ1', disabled: true),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('Temporarily disabled'), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.warning), findsOneWidget);
  });

  testWidgets('a failed page keeps the header and offers Retry', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page)
      ..pageError = CacheDetailsException('Could not read cache GC9XKQ1');
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('Could not read cache GC9XKQ1'), findsOneWidget);
    expect(find.text(_cache.name), findsOneWidget);
    expect(find.byKey(const ValueKey('details-error')), findsOneWidget);

    loader.pageError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('MapFan'), findsOneWidget);
    expect(find.byKey(const ValueKey('details-error')), findsNothing);
  });

  testWidgets('session expiry while loading asks the app to sign in', (
    tester,
  ) async {
    var expired = false;
    final loader = FakeDetailsLoader(page: _page)
      ..pageError = SessionExpiredException();
    await pumpCard(
      tester,
      loader: loader,
      onSessionExpired: () => expired = true,
    );
    await expand(tester);

    expect(expired, isTrue);
  });

  testWidgets('the description renders as rich text', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(
      find.textContaining('three stages', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('A quick walk by the river', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('both descriptions use the normal body size', (tester) async {
    await pumpCard(tester, loader: FakeDetailsLoader(page: _page));
    await expand(tester);

    for (final text in ['A quick walk by the river', 'three stages']) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.textContaining(text, findRichText: true),
      );
      expect(paragraph.text.style?.fontSize, 14);
    }
  });

  testWidgets('description text never shrinks below the body size', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        descriptionHtml:
            '<p>'
            '<font size="2">tinyfont</font><br>'
            '<small>smallfont</small><br>'
            '<span style="font-size: 10px">tenpx</span><br>'
            '<big>bigfont</big><br>'
            '<span style="font-size: 24px">titlefont</span>'
            '</p>',
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(_cardTextFontSize(tester, 'tinyfont'), 14);
    expect(_cardTextFontSize(tester, 'smallfont'), 14);
    expect(_cardTextFontSize(tester, 'tenpx'), 14);
    expect(_cardTextFontSize(tester, 'bigfont'), greaterThan(14));
    expect(_cardTextFontSize(tester, 'titlefont'), 24);
  });

  testWidgets('the description floor follows the system text scale', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        descriptionHtml: '<p><font size="2">scaledfont</font></p>',
      ),
    );
    await pumpCard(
      tester,
      loader: loader,
      textScaler: const TextScaler.linear(2),
    );
    await expand(tester);

    expect(_cardTextFontSize(tester, 'scaledfont'), 28);
  });

  testWidgets('dark theme lifts author colours in descriptions and logs', (
    tester,
  ) async {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF388E3C),
      brightness: Brightness.dark,
    );
    final loader = FakeDetailsLoader(
      page: CacheDetails(
        geocode: _page.geocode,
        descriptionHtml: '<p><font color="maroon">To find the cache</font></p>',
      ),
      logs: const [
        CacheLog(
          type: 'Found it',
          author: 'anytar',
          date: '11/14/2026',
          text: '<span style="color: maroon">Found only a magnet</span>',
        ),
      ],
    );
    await pumpCard(
      tester,
      loader: loader,
      theme: ThemeData(colorScheme: scheme, brightness: Brightness.dark),
    );
    await expand(tester);

    final descriptionColor = _cardTextColor(tester, 'To find the cache');
    expect(descriptionColor, isNotNull);
    expect(
      _contrast(descriptionColor!, scheme.surface),
      greaterThanOrEqualTo(4.5),
    );

    await scrollTo(tester, find.byKey(const ValueKey('log-0')));
    final logColor = _cardTextColor(tester, 'Found only a magnet');
    expect(logColor, isNotNull);
    expect(_contrast(logColor!, scheme.surface), greaterThanOrEqualTo(4.5));
  });

  testWidgets('a theme change refreshes author colours', (tester) async {
    final lightScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF388E3C),
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF388E3C),
      brightness: Brightness.dark,
    );
    final loader = FakeDetailsLoader(
      page: CacheDetails(
        geocode: _page.geocode,
        descriptionHtml: '<p><font color="maroon">To find the cache</font></p>',
      ),
    );
    await pumpCard(
      tester,
      loader: loader,
      theme: ThemeData(colorScheme: lightScheme),
    );
    await expand(tester);
    expect(
      _cardTextColor(tester, 'To find the cache'),
      const Color(0xFF800000),
    );

    await pumpCard(
      tester,
      loader: loader,
      theme: ThemeData(colorScheme: darkScheme, brightness: Brightness.dark),
    );
    final darkColor = _cardTextColor(tester, 'To find the cache');
    expect(darkColor, isNotNull);
    expect(
      _contrast(darkColor!, darkScheme.surface),
      greaterThanOrEqualTo(4.5),
    );

    await pumpCard(
      tester,
      loader: loader,
      theme: ThemeData(colorScheme: lightScheme),
    );
    expect(
      _cardTextColor(tester, 'To find the cache'),
      const Color(0xFF800000),
    );
  });

  testWidgets('the description can be selected', (tester) async {
    await pumpCard(tester, loader: FakeDetailsLoader(page: _page));
    await expand(tester);

    await selectText(
      tester,
      find.textContaining('three stages', findRichText: true),
    );

    expect(menuShown(tester), isTrue);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
  });

  testWidgets('consecutive description paragraphs keep a gap', (tester) async {
    final loader = FakeDetailsLoader(
      page: CacheDetails(
        geocode: _page.geocode,
        descriptionHtml: '<p>First paragraph.</p><p>Second paragraph.</p>',
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    final first = tester.getRect(
      find.textContaining('First paragraph', findRichText: true),
    );
    final second = tester.getRect(
      find.textContaining('Second paragraph', findRichText: true),
    );

    expect(second.top - first.bottom, greaterThan(8));
  });

  testWidgets('each description paragraph caches its own pixels', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: longDescription());
    await pumpCard(tester, loader: loader);
    await expand(tester);
    final paragraph = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('description-block-1')),
    );
    expect(paragraph.debugNeedsPaint, isFalse);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -40));
    await tester.pump();

    expect(paragraph.debugNeedsPaint, isFalse);
  });

  testWidgets('the selection menu goes behind the bottom edge with the text', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: longDescription());
    await pumpCard(tester, loader: loader);
    await expand(tester);

    // Bring a paragraph near the bottom into view and select it.
    await tester.ensureVisible(
      find.textContaining('Paragraph 19', findRichText: true),
    );
    await tester.pumpAndSettle();
    await selectText(
      tester,
      find.textContaining('Paragraph 19', findRichText: true),
    );
    expect(menuShown(tester), isTrue);

    final card = tester.getRect(find.byType(CustomScrollView));
    final shown = tester.getRect(find.text('Copy'));
    expect(shown.top, greaterThan(card.top));
    expect(shown.bottom, lessThan(card.bottom));

    // Drag the content down: the paragraph and its menu go below the card
    // instead of being pinned above the bottom edge.
    await tester.dragFrom(const Offset(30, 300), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Copy')).top, greaterThan(card.bottom));

    // Scrolling down again brings the menu back with the paragraph.
    await tester.ensureVisible(
      find.textContaining('Paragraph 19', findRichText: true),
    );
    await tester.pumpAndSettle();
    final back = tester.getRect(find.text('Copy'));
    expect(back.top, greaterThan(card.top));
    expect(back.bottom, lessThan(card.bottom));
  });

  testWidgets('the selection menu goes behind the header with the text', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: longDescription());
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await selectText(
      tester,
      find.textContaining('Paragraph 0', findRichText: true),
    );
    expect(menuShown(tester), isTrue);

    final card = tester.getRect(find.byType(CustomScrollView));
    await tester.dragFrom(const Offset(30, 800), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Copy')).top, lessThan(card.top));

    await tester.dragFrom(const Offset(30, 800), const Offset(0, 500));
    await tester.pumpAndSettle();
    final back = tester.getRect(find.text('Copy'));
    expect(back.top, greaterThan(card.top));
    expect(back.bottom, lessThan(card.bottom));
  });

  testWidgets('a card section keeps its pixels while the card scrolls', (
    tester,
  ) async {
    await pumpCard(tester, loader: FakeDetailsLoader(page: _page));
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('description')));
    final section = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('section-description')),
    );
    expect(section.debugNeedsPaint, isFalse);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -40));
    await tester.pump();

    expect(section.debugNeedsPaint, isFalse);
  });

  testWidgets('a cache without a description says so', (tester) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(geocode: 'GC9XKQ1'),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('No description on this cache.'), findsOneWidget);
  });

  testWidgets('the hint can be shown and hidden again', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('Under the bench by the gate'), findsNothing);
    expect(find.byKey(const ValueKey('hint-hide')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('hint-show')));
    await tester.pumpAndSettle();

    expect(find.text('Under the bench by the gate'), findsOneWidget);
    expect(find.byKey(const ValueKey('hint-text')), findsOneWidget);
    expect(find.byKey(const ValueKey('hint-hide')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('hint-hide')));
    await tester.pumpAndSettle();

    expect(find.text('Under the bench by the gate'), findsNothing);
    expect(find.byKey(const ValueKey('hint-text')), findsNothing);
    expect(find.byKey(const ValueKey('hint-show')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('hint-show')));
    await tester.pumpAndSettle();

    expect(find.text('Under the bench by the gate'), findsOneWidget);
  });

  testWidgets('attributes are chips with icons and labels', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('Dogs allowed'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('attribute-Dogs allowed')),
      findsOneWidget,
    );
  });

  testWidgets('a not-variant chip is shaded against a yes chip', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        attributes: [
          CacheAttribute(label: 'Dogs allowed'),
          CacheAttribute(label: 'Not wheelchair accessible', negative: true),
        ],
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    Color shade(String label) {
      final box = tester.widget<Container>(
        find.byKey(ValueKey('attribute-$label')),
      );
      return (box.decoration! as BoxDecoration).color!;
    }

    expect(shade('Dogs allowed'), isNot(shade('Not wheelchair accessible')));
  });

  testWidgets('a long attribute list shows eight chips and the rest on ask', (
    tester,
  ) async {
    final labels = [for (var i = 1; i <= 12; i++) 'Attribute $i'];
    final loader = FakeDetailsLoader(
      page: CacheDetails(
        geocode: 'GC9XKQ1',
        attributes: [for (final label in labels) CacheAttribute(label: label)],
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.byKey(ValueKey('attribute-${labels[7]}')), findsOneWidget);
    expect(find.byKey(ValueKey('attribute-${labels[8]}')), findsNothing);
    expect(find.text('Show all 12'), findsOneWidget);
    // The button's label sits on the chips' left edge, not the button's.
    expect(
      tester.getTopLeft(find.text('Show all 12')).dx,
      tester.getTopLeft(find.byKey(ValueKey('attribute-${labels[0]}'))).dx,
    );

    await tapVisible(tester, find.byKey(const ValueKey('attributes-all')));

    expect(find.byKey(ValueKey('attribute-${labels[11]}')), findsOneWidget);
    expect(find.text('Show all 12'), findsNothing);
  });

  testWidgets('section headers carry their Phosphor icons', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.byIcon(PhosphorIconsFill.article), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.lightbulb), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.listChecks), findsOneWidget);
  });

  testWidgets('waypoints show name, type and coordinates', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('Parking'), findsOneWidget);
    expect(find.textContaining('Parking Area'), findsWidgets);
    expect(find.textContaining('N 51° 27.100 W 002° 35.200'), findsOneWidget);
    expect(find.text('Free on Sundays'), findsOneWidget);
    expect(find.byTooltip('Copy waypoint coordinates'), findsOneWidget);
  });

  testWidgets('tapping a waypoint pill opens a map app', (tester) async {
    final urls = await pumpCardOpening(tester);
    await expand(tester);
    await tapVisible(tester, find.byKey(const ValueKey('open-waypoint-0')));

    expect(
      urls.single.toString(),
      'geo:51.451667,-2.586667?q=51.451667,-2.586667(Parking)',
    );
  });

  testWidgets('a waypoint copies from its button', (tester) async {
    final copied = captureClipboard(tester);
    final urls = await pumpCardOpening(tester);
    await expand(tester);
    await tapVisible(tester, find.byKey(const ValueKey('copy-waypoint-0')));

    expect(copied.single, 'N 51° 27.100 W 002° 35.200');
    expect(actionIcon('waypoint-0', Icons.check), findsOneWidget);
    expect(urls, isEmpty);
  });

  testWidgets('waypoints and trackables with the same name do not collide', (
    tester,
  ) async {
    const point = CacheWaypoint(
      name: 'Parking',
      coordinatesText: 'N 51° 27.100 W 002° 35.200',
      lat: 51.451667,
      lon: -2.586667,
    );
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        waypoints: [point, point],
        trackables: [
          CacheTrackable(
            name: 'Blue Bug',
            url: 'https://www.geocaching.com/track/details.aspx?tracker=TB1ABC',
          ),
          CacheTrackable(
            name: 'Blue Bug',
            url: 'https://www.geocaching.com/track/details.aspx?tracker=TB1ABD',
          ),
        ],
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.byKey(const ValueKey('waypoint-0-Parking')), findsOneWidget);
    expect(find.byKey(const ValueKey('waypoint-1-Parking')), findsOneWidget);
    expect(find.byKey(const ValueKey('trackable-0-Blue Bug')), findsOneWidget);
    expect(find.byKey(const ValueKey('trackable-1-Blue Bug')), findsOneWidget);
  });

  for (final (name, key, snippet) in [
    ('waypoints', 'help-waypoints', 'A waypoint is an extra place'),
    ('trackables', 'help-trackables', 'A trackable is a tag'),
    ('attributes', 'help-attributes', 'Attributes are the site'),
  ]) {
    testWidgets('$name explain themselves on request', (tester) async {
      final loader = FakeDetailsLoader(page: _page);
      await pumpCard(tester, loader: loader);
      await expand(tester);

      await tapVisible(tester, find.byKey(ValueKey(key)));

      expect(find.textContaining(snippet), findsOneWidget);
    });
  }

  testWidgets('a trackable opens its page on geocaching.com', (tester) async {
    final opened = <Uri>[];
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(
      tester,
      loader: loader,
      openUrl: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    await expand(tester);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('trackable-0-Blue Bug')),
    );

    expect(
      opened.single.toString(),
      'https://www.geocaching.com/track/details.aspx?tracker=TB1ABC',
    );
  });

  testWidgets('waypoint and trackable headers carry their icons', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.byIcon(PhosphorIconsFill.signpost), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.tag), findsWidgets);
  });

  testWidgets('empty waypoint and trackable lists hide their sections', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(geocode: 'GC9XKQ1', owner: 'MapFan'),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.byKey(const ValueKey('waypoints')), findsNothing);
    expect(find.byKey(const ValueKey('trackables')), findsNothing);
  });

  testWidgets('photos show as thumbnails and open the viewer', (tester) async {
    final loader = FakeDetailsLoader(page: _page, gallery: _photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('photos')));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.pumpAndSettle();

    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('the logs section shows the faces and the total', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _mixLogs(8, 2));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    // The header says the total; the strip says how the recent ones went.
    expect(find.text('Logs · 143 total'), findsOneWidget);
    expect(find.text('Recent logs'), findsOneWidget);
    expect(find.byType(LogFaces), findsOneWidget);
    expect(
      find.textContaining('8 found'),
      findsNothing,
      reason: 'ten faces already say it',
    );
  });

  testWidgets('older logs end the strip on the last face line', (tester) async {
    // Eight logs loaded, but the site counts 143, so older logs exist.
    final loader = FakeDetailsLoader(page: _page, logs: _mixLogs(8, 0));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    final last = tester.getRect(find.byKey(const ValueKey('face-7')));
    final cue = tester.getRect(find.text('…'));

    expect(find.text('oldest'), findsNothing);
    expect(
      cue.center.dy,
      closeTo(last.center.dy, 1),
      reason: 'the cue rides after the last face, not on a run of its own',
    );
  });

  testWidgets('the next page of logs loads under the first', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(30));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    expect(find.byKey(const ValueKey('log-24')), findsOneWidget);
    expect(find.byKey(const ValueKey('log-25')), findsNothing);
    expect(find.text('Show 25 more'), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('logs-more')));
    await tester.tap(find.byKey(const ValueKey('logs-more')));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const ValueKey('log-29')));
    expect(find.byKey(const ValueKey('log-25')), findsOneWidget);
    expect(find.byKey(const ValueKey('log-29')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('face-9')),
      findsOneWidget,
      reason: 'the faces strip still shows the newest ten',
    );
    expect(find.byKey(const ValueKey('face-10')), findsNothing);
  });

  testWidgets('an unknown total does not stop the paging', (tester) async {
    final page = const CacheDetails(geocode: 'GC9XKQ1');
    final loader = FakeDetailsLoader(page: page, logs: _makeLogs(30));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs-more')));

    expect(find.byKey(const ValueKey('logs-more')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('logs-more')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('log-29')));

    expect(find.byKey(const ValueKey('log-29')), findsOneWidget);
  });

  testWidgets('the load more button goes when every log is loaded', (
    tester,
  ) async {
    final page = const CacheDetails(geocode: 'GC9XKQ1', logCount: 30);
    final loader = FakeDetailsLoader(page: page, logs: _makeLogs(30));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs-more')));

    await tester.tap(find.byKey(const ValueKey('logs-more')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('logs-more')), findsNothing);
    expect(find.byKey(const ValueKey('log-29')), findsOneWidget);
  });

  testWidgets('an empty page retires the button', (tester) async {
    // The site can count a log the logbook no longer serves.
    final page = const CacheDetails(geocode: 'GC9XKQ1', logCount: 30);
    final loader = FakeDetailsLoader(page: page, logs: _makeLogs(29));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs-more')));

    await tester.tap(find.byKey(const ValueKey('logs-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('logs-more')), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('logs-more')));
    await tester.tap(find.byKey(const ValueKey('logs-more')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('logs-more')), findsNothing);
    expect(find.byKey(const ValueKey('log-28')), findsOneWidget);
  });

  testWidgets('a failed page keeps the logs already loaded', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(30));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs-more')));

    loader.logsError = CacheDetailsException('The logbook is unreachable');
    await tester.tap(find.byKey(const ValueKey('logs-more')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('log-24')), findsOneWidget);
    expect(find.byKey(const ValueKey('log-25')), findsNothing);
    expect(find.text('The logbook is unreachable'), findsOneWidget);

    loader.logsError = null;
    await tester.tap(find.byKey(const ValueKey('logs-more')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('log-29')));
    expect(find.byKey(const ValueKey('log-25')), findsOneWidget);
  });

  testWidgets('the total counts the site logs, even when there is one', (
    tester,
  ) async {
    final page = const CacheDetails(geocode: 'GC9XKQ1', logCount: 1);
    final loader = FakeDetailsLoader(page: page, logs: _makeLogs(1));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    expect(find.text('Logs · 1 total'), findsOneWidget);
  });

  testWidgets('the strip follows its label', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _mixLogs(8, 2));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    final label = tester.getRect(find.text('Recent logs'));
    final faces = tester.getRect(find.byKey(const ValueKey('face-0')));

    expect(faces.left, greaterThanOrEqualTo(label.right));
    expect(
      faces.left - label.right,
      lessThan(24),
      reason: 'the strip starts after the label, not against the far edge',
    );
  });

  testWidgets('the log labels hold at double text', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _mixLogs(8, 2));
    await pumpCard(
      tester,
      loader: loader,
      textScaler: const TextScaler.linear(2),
    );
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    expect(tester.takeException(), isNull);
    expect(find.text('Recent logs'), findsOneWidget);
  });

  testWidgets('the logs section says when there are none', (tester) async {
    await pumpCard(tester, loader: FakeDetailsLoader(page: _page));
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    expect(find.text('No logs yet'), findsOneWidget);
  });

  testWidgets('a short screen keeps the distance in the peek', (tester) async {
    tester.view.physicalSize = const Size(915, 412);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PinPopup(cache: _cache, distanceMeters: 523, onClose: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final peek = tester.getRect(find.byType(CustomScrollView));
    final distance = tester.getRect(find.text('523 m'));
    expect(distance.bottom, lessThanOrEqualTo(peek.bottom));
  });

  testWidgets('a log reads type, comment, then who and when', (tester) async {
    final loader = FakeDetailsLoader(
      page: _page,
      logs: const [
        CacheLog(
          type: 'Found it',
          author: 'anytar',
          date: '11/14/2026',
          text: 'Found only a magnet',
        ),
      ],
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('log-0')));

    final type = tester.getRect(find.text('Found it'));
    final comment = tester.getRect(
      find.textContaining('Found only a magnet', findRichText: true).first,
    );
    final meta = tester.getRect(find.text('anytar · 11/14/2026'));

    expect(type.top, lessThan(comment.top));
    expect(comment.top, lessThan(meta.top));
  });

  testWidgets('a log row keeps its pixels while the card scrolls', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: _page,
      logs: const [
        CacheLog(
          type: 'Found it',
          author: 'anytar',
          date: '11/14/2026',
          text: 'Found only a magnet',
        ),
      ],
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('log-0')));
    final row = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('log-raster-0')),
    );
    expect(row.debugNeedsPaint, isFalse);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -40));
    await tester.pump();

    expect(row.debugNeedsPaint, isFalse);
  });

  testWidgets('a log comment can be selected', (tester) async {
    final loader = FakeDetailsLoader(
      page: _page,
      logs: const [
        CacheLog(
          type: 'Found it',
          author: 'anytar',
          date: '11/14/2026',
          text: 'Found <b>only</b> a magnet',
        ),
      ],
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('log-0')));

    await selectText(
      tester,
      find.textContaining('Found only', findRichText: true),
    );

    expect(menuShown(tester), isTrue);
  });

  testWidgets('a day-first device writes the card dates its own way', (
    tester,
  ) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'GB',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    final loader = FakeDetailsLoader(
      page: const CacheDetails(geocode: 'GC9XKQ1', placedDate: '11/20/2019'),
      logs: const [
        CacheLog(
          type: 'Found it',
          author: 'TestCacher',
          date: '11/20/2026',
          text: 'TFTC',
        ),
      ],
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('20/11/2019'), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('log-0')));
    expect(find.text('TestCacher · 20/11/2026'), findsOneWidget);
  });

  testWidgets('the card dates use the account date format', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'GB',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    final loader = _CardLogger(
      page: const CacheDetails(geocode: 'GC9XKQ1', placedDate: '03/05/2019'),
      logs: const [
        CacheLog(
          type: 'Found it',
          author: 'TestCacher',
          date: '03/05/2026',
          text: 'TFTC',
        ),
      ],
      dateFormat: 'MM/dd/yyyy',
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('05/03/2019'), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('log-0')));
    expect(find.text('TestCacher · 05/03/2026'), findsOneWidget);
  });

  testWidgets('every log row carries its own face', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _mixLogs(1, 1));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    expect(find.byKey(const ValueKey('log-face-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('log-face-1')), findsOneWidget);
  });

  testWidgets('the log list opens and closes with its own rule', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(3));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    final start = tester.getRect(find.byKey(const ValueKey('logs-rule-start')));
    final end = tester.getRect(find.byKey(const ValueKey('logs-rule-end')));
    final first = tester.getRect(find.byKey(const ValueKey('log-0')));
    final last = tester.getRect(find.byKey(const ValueKey('log-2')));

    expect(start.bottom, lessThanOrEqualTo(first.top));
    expect(end.top, greaterThanOrEqualTo(last.bottom));
    expect(
      tester
          .widget<Divider>(
            find.descendant(
              of: find.byKey(const ValueKey('logs-rule-start')),
              matching: find.byType(Divider),
            ),
          )
          .indent,
      greaterThan(0),
      reason: 'inset, so entries and sections do not wear the same rule',
    );
    expect(find.byKey(const ValueKey('log-divider-1')), findsNothing);
  });

  testWidgets('log rows show type, author, date and text', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(15));
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('log-9')));

    expect(find.byKey(const ValueKey('log-9')), findsOneWidget);
    expect(find.text('Found it'), findsWidgets);
    expect(find.textContaining('Finder10'), findsOneWidget);
    expect(find.textContaining('05/03/2026'), findsWidgets);
    expect(find.textContaining('Nice walk', findRichText: true), findsWidgets);
  });

  testWidgets('a log with fewer than ten entries shows what it has', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(3));
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('log-2')));

    expect(find.byKey(const ValueKey('log-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('log-3')), findsNothing);
  });

  testWidgets('a failed logbook offers Retry and keeps the rest', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(10))
      ..logsError = CacheDetailsException('The site did not return the logs');
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('logs-error')));
    expect(find.text('The site did not return the logs'), findsOneWidget);
    expect(find.byKey(const ValueKey('description')), findsOneWidget);

    loader.logsError = null;
    await tapVisible(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('logs-error')),
        matching: find.text('Retry'),
      ),
    );
    await scrollTo(tester, find.byKey(const ValueKey('log-0')));

    expect(find.byKey(const ValueKey('log-0')), findsOneWidget);
  });

  testWidgets('photos and logs headers carry their icons', (tester) async {
    final loader = FakeDetailsLoader(
      page: _page,
      gallery: _photos,
      logs: _makeLogs(10),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('photos')));
    expect(find.byIcon(PhosphorIconsFill.images), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('logs')));
    expect(find.byIcon(PhosphorIconsFill.chatsCircle), findsOneWidget);
  });

  testWidgets('a premium only cache shows locked skeletons, heading and link', (
    tester,
  ) async {
    await pumpLockedCard(tester);

    expect(find.byKey(const ValueKey('premium-notice')), findsOneWidget);
    expect(find.byKey(const ValueKey('locked-skeleton-top')), findsOneWidget);
    expect(find.byKey(const ValueKey('locked-notice')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('locked-skeleton-bottom')),
      findsOneWidget,
    );
    expect(find.text('Geocaching Premium\nMembers Only'), findsOneWidget);
    expect(find.text('Get Premium on geocaching.com'), findsOneWidget);
    expect(find.text('Premium members only'), findsNothing);
    expect(find.textContaining('not by this app'), findsNothing);
    expect(find.textContaining('https://'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.byKey(const ValueKey('log-cache')), findsOneWidget);
    expect(find.text('Coordinates'), findsNothing);
    expect(find.text('GC9XKQ2'), findsOneWidget);

    final top = tester.getRect(
      find.byKey(const ValueKey('locked-skeleton-top')),
    );
    final notice = tester.getRect(find.byKey(const ValueKey('locked-notice')));
    final bottom = tester.getRect(
      find.byKey(const ValueKey('locked-skeleton-bottom')),
    );
    expect(top.bottom, lessThanOrEqualTo(notice.top));
    expect(notice.bottom, lessThanOrEqualTo(bottom.top));
  });

  testWidgets('the Premium link opens geocaching.com membership', (
    tester,
  ) async {
    final opened = <Uri>[];
    await pumpLockedCard(
      tester,
      openUrl: (url) async {
        opened.add(url);
        return true;
      },
    );
    await tapVisible(tester, find.byKey(const ValueKey('get-premium')));

    expect(opened.single.toString(), 'https://payments.geocaching.com/');
  });

  testWidgets('a failed Premium link shows the geocaching.com SnackBar', (
    tester,
  ) async {
    await pumpLockedCard(tester, openUrl: (_) async => false);
    await tapVisible(tester, find.byKey(const ValueKey('get-premium')));

    expect(find.text('Could not open geocaching.com'), findsOneWidget);
  });

  testWidgets('the Premium locked notice fits at 2x text', (tester) async {
    await pumpLockedCard(tester, textScaler: TextScaler.linear(2));
    await scrollTo(tester, find.byKey(const ValueKey('get-premium')));

    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a description picture opens the viewer', (tester) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        descriptionHtml: '<p><img src="/images/x.jpg" alt="x"></p>',
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(
      tester,
      find.byKey(
        const ValueKey(
          'description-image-https://www.geocaching.com/images/x.jpg',
        ),
      ),
    );
    await tapVisible(
      tester,
      find.byKey(
        const ValueKey(
          'description-image-https://www.geocaching.com/images/x.jpg',
        ),
      ),
    );

    expect(find.text('1 / 1'), findsOneWidget);
  });

  testWidgets('a linked description picture opens its link, not the viewer', (
    tester,
  ) async {
    final opened = <Uri>[];
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        descriptionHtml:
            '<p><a href="https://example.com/check">'
            '<img src="/images/x.jpg" alt="check"></a></p>',
      ),
    );
    await pumpCard(
      tester,
      loader: loader,
      openUrl: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    await expand(tester);

    final picture = find.byKey(
      const ValueKey(
        'description-image-https://www.geocaching.com/images/x.jpg',
      ),
    );
    await scrollTo(tester, picture);
    await tapVisible(tester, picture);

    expect(opened.single.toString(), 'https://example.com/check');
    expect(find.text('1 / 1'), findsNothing);
  });

  testWidgets('description images across short and long swipe together', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        shortDescriptionHtml: '<p><img src="/images/a.jpg" alt="A"></p>',
        descriptionHtml:
            '<p><img src="/images/b.jpg" alt="B"></p>'
            '<p><img src="/images/c.jpg" alt="C"></p>',
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    final picture = find.byKey(
      const ValueKey(
        'description-image-https://www.geocaching.com/images/b.jpg',
      ),
    );
    await scrollTo(tester, picture);
    await tapVisible(tester, picture);

    expect(find.text('2 / 3'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.text('3 / 3'), findsOneWidget);
  });

  testWidgets('a linked description picture stays out of the strip', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        shortDescriptionHtml:
            '<p><img src="/images/a.jpg" alt="A"></p>'
            '<p><a href="https://example.com/check">'
            '<img src="/images/x.jpg" alt="check"></a></p>',
        descriptionHtml: '<p><img src="/images/b.jpg" alt="B"></p>',
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    final picture = find.byKey(
      const ValueKey(
        'description-image-https://www.geocaching.com/images/b.jpg',
      ),
    );
    await scrollTo(tester, picture);
    await tapVisible(tester, picture);

    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('a repeated description image URL opens at its own position', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        shortDescriptionHtml: '<p><img src="/images/x.jpg" alt="first"></p>',
        descriptionHtml: '<p><img src="/images/x.jpg" alt="second"></p>',
      ),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    final picture = find
        .byKey(
          const ValueKey(
            'description-image-https://www.geocaching.com/images/x.jpg',
          ),
        )
        .last;
    await scrollTo(tester, picture);
    await tapVisible(tester, picture);

    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('photo thumbnails are labelled for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final loader = FakeDetailsLoader(page: _page, gallery: _photos);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('photos')));

    expect(
      tester.getSemantics(find.byKey(const ValueKey('photo-0'))).label,
      contains('One'),
    );
    handle.dispose();
  });

  testWidgets('a long attribute label wraps instead of overflowing', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        attributes: [
          CacheAttribute(
            label: 'Wheelchair accessible with a long ramp and a wide gate',
          ),
        ],
      ),
    );
    await pumpCard(tester, loader: loader, textScaler: TextScaler.linear(2));
    await expand(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('log text with quotes, emoji and HTML renders', (tester) async {
    final loader = FakeDetailsLoader(
      page: _page,
      logs: const [
        CacheLog(
          type: 'Found it',
          author: 'A',
          date: '01/01/2026',
          text: '“Quoted” 🎉 <b>bold</b>',
        ),
      ],
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('log-0')));

    expect(find.textContaining('Quoted', findRichText: true), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final (name, href, expected) in [
    ('ignores a non-web scheme', 'javascript:alert(1)', null),
    (
      'opens its absolute address',
      '../seek/x',
      'https://www.geocaching.com/seek/x',
    ),
  ]) {
    testWidgets('a description link $name', (tester) async {
      final opened = <Uri>[];
      final loader = FakeDetailsLoader(
        page: CacheDetails(
          geocode: 'GC9XKQ1',
          descriptionHtml: '<p><a href="$href">open me</a></p>',
        ),
      );
      await pumpCard(
        tester,
        loader: loader,
        openUrl: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      await expand(tester);

      await tester.tapOnText(find.textRange.ofSubstring('open me'));
      await tester.pumpAndSettle();

      expect(
        opened.map((uri) => uri.toString()).toList(),
        expected == null ? isEmpty : [expected],
      );
    });
  }

  testWidgets('description and log HTML survive a rebuild', (tester) async {
    final opened = <Uri>[];
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        descriptionHtml:
            '<p>Riverside description.</p>'
            '<p><img src="/images/x.jpg" alt="x"></p>',
      ),
      logs: [
        const CacheLog(
          type: 'Found it',
          author: 'Linker',
          date: '05/03/2026',
          text: '<a href="../seek/x">linked log</a>',
        ),
        ..._makeLogs(29),
      ],
    );
    await pumpCard(
      tester,
      loader: loader,
      openUrl: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('logs-more')));
    await tester.tap(find.byKey(const ValueKey('logs-more')));
    await tester.pumpAndSettle();

    final description = find.textContaining(
      'Riverside description',
      findRichText: true,
    );
    await scrollTo(tester, description);
    expect(description, findsOneWidget);

    final logLink = find.textContaining('linked log', findRichText: true);
    await scrollTo(tester, logLink);
    expect(logLink, findsOneWidget);
    await tester.tapOnText(find.textRange.ofSubstring('linked log'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), 'https://www.geocaching.com/seek/x');

    final picture = find.byKey(
      const ValueKey(
        'description-image-https://www.geocaching.com/images/x.jpg',
      ),
    );
    expect(picture, findsOneWidget);
    await tapVisible(tester, picture);
    expect(find.text('1 / 1'), findsOneWidget);
  });

  testWidgets('a log picture opens the viewer at its own index', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(
      page: _page,
      logs: const [
        CacheLog(
          type: 'Found it',
          author: 'A',
          date: '01/01/2026',
          text: 'x',
          images: [
            CacheImage(url: 'https://example.test/1.jpg'),
            CacheImage(url: 'https://example.test/2.jpg'),
          ],
        ),
      ],
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await scrollTo(tester, find.byKey(const ValueKey('log-image-0-1')));
    final thumbnail = tester.widget<CachedNetworkImage>(
      find.descendant(
        of: find.byKey(const ValueKey('log-image-0-1')),
        matching: find.byType(CachedNetworkImage),
      ),
    );
    expect(
      thumbnail.memCacheWidth,
      64,
      reason: 'a 64 dp tile decodes at its own pixels on a 1x screen',
    );
    await tapVisible(tester, find.byKey(const ValueKey('log-image-0-1')));

    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('a fling on the expanded content keeps moving after lift', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(10));
    await pumpCard(tester, loader: loader);
    await expand(tester);
    final content = find.byType(CustomScrollView);
    await tester.drag(content, const Offset(0, -150));
    await tester.pumpAndSettle();

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final before = position.pixels;

    await tester.fling(content, const Offset(0, -100), 2000);
    await tester.pump();
    final atLift = position.pixels;
    await tester.pump(const Duration(milliseconds: 150));
    final later = position.pixels;

    expect(atLift, greaterThan(before));
    expect(later, greaterThan(atLift), reason: 'the fling stopped at lift');
  });

  testWidgets('Log cache and a skeleton show while the page loads', (
    tester,
  ) async {
    final gate = Completer<void>();
    final loader = _CardLogger(page: _page)..pageGate = gate;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CacheDetailsView(
              cache: _cache,
              loader: loader,
              onSessionExpired: () {},
              openUrl: (_) async => true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('log-cache')), findsOneWidget);
    expect(find.byKey(const ValueKey('details-loading')), findsOneWidget);
    expect(find.text('Loading details…'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('details-loading')), findsNothing);
  });

  testWidgets('the history button opens my logs when I have one', (
    tester,
  ) async {
    final loader = _CardLogger(
      page: _page,
      myLogs: const [
        CacheLog(
          type: 'Found it',
          author: 'TestCacher',
          date: '05/03/2026',
          text: 'TFTC',
          code: 'GL1',
        ),
      ],
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.byKey(const ValueKey('my-logs')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('my-logs')));
    await tester.pumpAndSettle();

    expect(find.text('My logs'), findsOneWidget);
    expect(find.byKey(const ValueKey('my-log-GL1')), findsOneWidget);
  });

  testWidgets('a delete that lands after the card is gone does not throw', (
    tester,
  ) async {
    final gate = Completer<void>();
    final loader = _CardLogger(
      page: _page,
      myLogs: const [
        CacheLog(
          type: 'Found it',
          author: 'TestCacher',
          date: '05/03/2026',
          text: 'TFTC',
          code: 'GL1',
        ),
      ],
    )..deleteGate = gate;
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await tester.tap(find.byKey(const ValueKey('my-logs')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('delete-GL1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();

    Navigator.of(tester.element(find.byType(MyLogsScreen))).pop();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    gate.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('no own log means no history button', (tester) async {
    await pumpCard(tester, loader: _CardLogger(page: _page));
    await expand(tester);

    expect(find.byKey(const ValueKey('my-logs')), findsNothing);
  });

  for (final (name, loader, count) in <(String, CacheDetailsLoader, int)>[
    (
      'the card offers Log cache when the loader can post',
      _CardLogger(page: _page),
      1,
    ),
    (
      'the card hides Log cache when the loader cannot post',
      FakeDetailsLoader(page: _page),
      0,
    ),
  ]) {
    testWidgets(name, (tester) async {
      await pumpCard(tester, loader: loader);
      await expand(tester);

      expect(find.byKey(const ValueKey('log-cache')), findsNWidgets(count));
    });
  }

  testWidgets('tapping Log cache opens the form', (tester) async {
    await pumpCard(tester, loader: _CardLogger(page: _page));
    await expand(tester);

    await tester.tap(find.byKey(const ValueKey('log-cache')));
    await tester.pumpAndSettle();

    expect(find.byType(LogCacheScreen), findsOneWidget);
    expect(find.text('Found it'), findsOneWidget);
  });

  testWidgets('a page refresh keeps the loaded content and no skeleton', (
    tester,
  ) async {
    final loader = _CardLogger(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    final gate = Completer<void>();
    loader.pageGate = gate;

    await tester.tap(find.byKey(const ValueKey('log-cache')));
    await tester.pumpAndSettle();
    final editor = tester.widget<LogEditor>(find.byType(LogEditor));
    editor.controller.replaceText(
      0,
      0,
      'TFTC',
      const TextSelection.collapsed(offset: 4),
    );
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('details-loading')), findsNothing);
    expect(find.byKey(const ValueKey('log-cache')), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a posted log calls onLogged and reloads the page', (
    tester,
  ) async {
    final loader = _CardLogger(page: _page);
    final logged = <int>[];
    await pumpCard(tester, loader: loader, onLogged: logged.add);
    await expand(tester);

    await tester.tap(find.byKey(const ValueKey('log-cache')));
    await tester.pumpAndSettle();
    final editor = tester.widget<LogEditor>(find.byType(LogEditor));
    editor.controller.replaceText(
      0,
      0,
      'TFTC',
      const TextSelection.collapsed(offset: 4),
    );
    await tester.pump();
    await tester.tap(find.text('Post find'));
    await tester.pumpAndSettle();

    expect(logged, [2]);
    expect(loader.pageCalls, 2);
  });
}

class _CardLogger extends FakeDetailsLoader implements CacheLogger {
  _CardLogger({
    super.page,
    super.logs,
    this.myLogs = const [],
    this.dateFormat,
  });

  List<CacheLog> myLogs;
  final String? dateFormat;

  /// Holds a delete open so a test can dispose the card before it lands.
  Completer<void>? deleteGate;

  @override
  Future<LogFormInfo> loadLogForm(String geocode, {String? logCode}) async =>
      const LogFormInfo(logTypes: [2]);

  @override
  Future<UserProfile> profile() async =>
      UserProfile(username: 'TestCacher', dateFormat: dateFormat);

  @override
  Future<int?> loadFavoritePoints(String referenceCode) async => null;

  @override
  Future<List<InventoryTrackable>> loadTrackableInventory() async => const [];

  @override
  Future<String> createLog(LogDraft draft) async => 'GL1';

  @override
  Future<List<CacheLog>> fetchMyLogs(
    CacheDetails details, {
    int logPage = 1,
  }) async => myLogs;

  @override
  Future<void> updateLog(String code, LogDraft draft) async {}

  @override
  Future<void> deleteLog(String code) async {
    final gate = deleteGate;
    if (gate != null) await gate.future;
    myLogs = myLogs.where((log) => log.code != code).toList();
  }

  @override
  Future<String> uploadLogPhoto(
    String logReferenceCode,
    Uint8List bytes,
  ) async => 'g1';

  @override
  Future<void> describeLogPhoto(
    String logReferenceCode,
    String guid, {
    required String name,
    required String description,
  }) async {}

  @override
  Future<void> deleteLogPhoto(String logReferenceCode, String guid) async {}
}
