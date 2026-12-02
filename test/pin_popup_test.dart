import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/api/cache_details.dart';
import 'package:geocache/api/cache_details_loader.dart';
import 'package:geocache/api/geocaching_client.dart';
import 'package:geocache/map/cache_pin.dart';
import 'package:geocache/map/pin_popup.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

import 'support/fake_details_loader.dart';

const _cache = Cache(
  geocode: 'GC9XKQ1',
  name: 'Riverside Walk',
  typeId: 2,
  typeName: 'Traditional Cache',
  lat: 51.45451,
  lon: -2.58791,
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

void main() {
  var closed = false;
  final extents = <double>[];

  Future<void> pumpCard(
    WidgetTester tester, {
    Cache cache = _cache,
    TextScaler textScaler = TextScaler.noScaling,
    CacheDetailsLoader? loader,
    VoidCallback? onSessionExpired,
    Future<bool> Function(Uri url)? openUrl,
  }) async {
    closed = false;
    extents.clear();
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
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
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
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

  // The details rows exist only while the card is expanded. The sheet's own
  // extent says where it came to rest; content presence is not the test,
  // because the body's rows are built even when scrolled out of view.
  bool isExpanded() => extents.isNotEmpty && extents.last > 0.5;
  bool isOpen() => find.text(_cache.name).evaluate().isNotEmpty;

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

  testWidgets('the close button slides the card away before closing', (
    tester,
  ) async {
    await pumpCard(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pump(const Duration(milliseconds: 60));

    expect(closed, isFalse, reason: 'the card is still sliding out');

    await tester.pump(const Duration(milliseconds: 250));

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
      expect(scroll.maxScrollExtent, 0);
    });
  }

  testWidgets('the peek reads title, type, then a quiet distance', (
    tester,
  ) async {
    await pumpCard(tester);

    final distance = tester.widget<Text>(find.text('523 m'));
    final theme = Theme.of(tester.element(find.text('523 m')));
    expect(distance.style?.color, theme.colorScheme.onSurfaceVariant);
    expect(
      distance.style?.fontSize,
      theme.textTheme.labelMedium?.fontSize,
      reason: 'the distance is a label under the type, not a second body line',
    );
    expect(
      tester.getTopLeft(find.text('523 m')).dy,
      greaterThan(tester.getTopLeft(find.text('Traditional Cache')).dy),
    );
  });

  testWidgets('the peek never loads details', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);

    expect(loader.pageCalls, 0);
    expect(find.byKey(const ValueKey('details-loading')), findsNothing);
  });

  testWidgets('the first expand loads details once', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);

    await expand(tester);
    expect(loader.pageCalls, 1);
    expect(loader.geocodes, ['GC9XKQ1'], reason: 'the card asks for its pin');

    await collapse(tester);
    await expand(tester);

    expect(loader.pageCalls, 1);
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

      expect(fact('Difficulty').width, fact('Owner').width);
      expect(fact('Terrain').top, fact('Difficulty').top);
      expect(fact('Size').top, greaterThan(fact('Difficulty').top));
      expect(fact('Favourites').top, fact('Size').top);
      expect(fact('Owner').top, greaterThan(fact('Size').top));
      expect(fact('Placed').top, fact('Owner').top);
      expect(tester.takeException(), isNull);
    });
  }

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

  testWidgets('the peek row marks a found cache without expanding', (
    tester,
  ) async {
    await pumpCard(tester, cache: _foundCache);

    expect(find.byType(StatusFace), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(PhosphorIconsFill.smiley)).color,
      foundFaceColor,
    );
  });

  testWidgets('the peek row marks a DNF cache red without expanding', (
    tester,
  ) async {
    await pumpCard(tester, cache: _dnfCache);

    expect(find.byType(StatusFace), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(PhosphorIconsFill.smileySad)).color,
      dnfFaceColor,
    );
  });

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

  testWidgets('a cache without a description says so', (tester) async {
    final loader = FakeDetailsLoader(
      page: const CacheDetails(geocode: 'GC9XKQ1'),
    );
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('No description on this cache.'), findsOneWidget);
  });

  testWidgets('the hint stays hidden until asked', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('Under the bench by the gate'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('hint-show')));
    await tester.pumpAndSettle();

    expect(find.text('Under the bench by the gate'), findsOneWidget);
    expect(find.byKey(const ValueKey('hint-text')), findsOneWidget);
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
    expect(find.byTooltip('Copy coordinates'), findsOneWidget);
  });

  testWidgets('tapping a waypoint copies decimal coordinates', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);
    await tapVisible(tester, find.byKey(const ValueKey('waypoint-0-Parking')));

    expect(calls, hasLength(1));
    expect((calls.single.arguments as Map)['text'], '51.451667, -2.586667');
    expect(find.text('Coordinates copied'), findsOneWidget);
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

  testWidgets('waypoints explain themselves on request', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await tapVisible(tester, find.byKey(const ValueKey('help-waypoints')));

    expect(find.textContaining('A waypoint is an extra place'), findsOneWidget);
  });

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

  testWidgets('trackables explain themselves on request', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await tapVisible(tester, find.byKey(const ValueKey('help-trackables')));

    expect(find.textContaining('A trackable is a tag'), findsOneWidget);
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

  testWidgets('the logs header carries the site total', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(10));
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('logs')));

    expect(find.text('Logs'), findsOneWidget);
    expect(find.text('newest 10 of 143'), findsOneWidget);
  });

  testWidgets('ten log rows show type, author, date and text', (tester) async {
    final loader = FakeDetailsLoader(page: _page, logs: _makeLogs(15));
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await scrollTo(tester, find.byKey(const ValueKey('log-9')));

    expect(find.byKey(const ValueKey('log-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('log-10')), findsNothing);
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
    expect(find.text('newest 3 of 143'), findsOneWidget);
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

  testWidgets('a premium only cache shows a notice, not a Retry', (
    tester,
  ) async {
    final loader = FakeDetailsLoader(page: _page)
      ..pageError = PremiumOnlyException();
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text('Details are for Premium members only'), findsOneWidget);
    expect(find.byKey(const ValueKey('premium-notice')), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(find.text(_cache.name), findsOneWidget);
    expect(find.text('GC9XKQ1'), findsOneWidget);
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

  testWidgets('attributes explain themselves on request', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    await tapVisible(tester, find.byKey(const ValueKey('help-attributes')));

    expect(find.textContaining('Attributes are the site'), findsOneWidget);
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

  testWidgets('a description link opens its absolute address', (tester) async {
    final opened = <Uri>[];
    final loader = FakeDetailsLoader(
      page: const CacheDetails(
        geocode: 'GC9XKQ1',
        descriptionHtml: '<p><a href="../seek/x">open me</a></p>',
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

    expect(opened.single.toString(), 'https://www.geocaching.com/seek/x');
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
      128,
      reason: 'a 64 dp tile must not decode the full-size log photo',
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

  testWidgets('the type help explains the cache type', (tester) async {
    final loader = FakeDetailsLoader(page: _page);
    await pumpCard(tester, loader: loader);
    await expand(tester);

    expect(find.text(Cache.types[2]!.description), findsNothing);

    await tester.tap(find.byKey(const ValueKey('type-help')));
    await tester.pumpAndSettle();

    expect(find.text(Cache.types[2]!.description), findsOneWidget);
  });
}
