import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache.dart';
import 'package:geocache/map/pin_popup.dart';

const _cache = Cache(
  geocode: 'GC9XKQ1',
  name: 'Riverside Walk',
  typeId: 2,
  typeName: 'Traditional Cache',
  lat: 51.45451,
  lon: -2.58791,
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
            ),
          ),
        ),
      ),
    );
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

  // The details rows exist only while the card is expanded.
  bool isExpanded() => find.text('Code').evaluate().isNotEmpty;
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

  testWidgets('the header button expands and collapses the card', (
    tester,
  ) async {
    await pumpCard(tester);

    await tester.tap(find.byTooltip('Expand'));
    await tester.pumpAndSettle();

    expect(isExpanded(), isTrue);

    await tester.tap(find.byTooltip('Collapse'));
    await tester.pumpAndSettle();

    expect(isExpanded(), isFalse);
    expect(isOpen(), isTrue);
  });

  testWidgets('collapsing while the card expands does not push it back up', (
    tester,
  ) async {
    await pumpCard(tester);

    await tester.tap(find.byTooltip('Expand'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.byTooltip('Collapse'));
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

      final peek = tester.getRect(find.byType(ListView));
      final distance = tester.getRect(find.text('523 m'));
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;

      expect(distance.bottom, lessThanOrEqualTo(peek.bottom));
      expect(scroll.maxScrollExtent, 0);
    });
  }
}
