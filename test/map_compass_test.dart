import 'dart:math' as math;
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/map_compass.dart';
import 'package:latlong2/latlong.dart';

import 'support/tile_provider.dart';

void main() {
  /// The widget in its production position: over a real map, top right.
  Future<MapController> pumpCompass(
    WidgetTester tester, {
    double textScale = 1,
  }) async {
    final controller = MapController();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: Stack(
                children: [
                  FlutterMap(
                    mapController: controller,
                    options: const MapOptions(
                      initialCenter: LatLng(51.45, -2.59),
                      initialZoom: 14,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        tileProvider: NullTileProvider(),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.topRight,
                    child: SafeArea(
                      minimum: const EdgeInsets.only(top: 12, right: 12),
                      child: MapCompass(controller: controller),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  testWidgets('the compass is a 48 dp button that says what it does', (
    tester,
  ) async {
    await pumpCompass(tester);

    expect(
      tester.getSize(find.byKey(const ValueKey('map-compass'))),
      const Size.square(48),
    );
    expect(find.byTooltip('Reset map to north'), findsOneWidget);
  });

  testWidgets('the needle turns with the map', (tester) async {
    final controller = await pumpCompass(tester);

    controller.rotate(30);
    await tester.pump();

    final transform = tester.widget<Transform>(
      find.byKey(const ValueKey('compass-needle')),
    );
    expect(
      transform.transform.storage[0],
      closeTo(math.cos(math.pi / 6), 1e-9),
    );
    expect(
      transform.transform.storage[1],
      closeTo(math.sin(math.pi / 6), 1e-9),
    );
  });

  testWidgets('the compass dims when north is already up', (tester) async {
    final controller = await pumpCompass(tester);
    double opacity() => tester
        .widget<Opacity>(find.byKey(const ValueKey('compass-opacity')))
        .opacity;

    expect(opacity(), lessThan(1));

    controller.rotate(30);
    await tester.pump();
    expect(opacity(), 1);

    controller.rotate(0);
    await tester.pump();
    expect(opacity(), lessThan(1));
  });

  testWidgets('tapping the compass turns north up and keeps the view', (
    tester,
  ) async {
    final controller = await pumpCompass(tester);
    controller.rotate(30);
    await tester.pump();
    final center = controller.camera.center;
    final zoom = controller.camera.zoom;

    await tester.tap(find.byKey(const ValueKey('map-compass')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final mid = controller.camera.rotation;
    expect(mid, greaterThan(0));
    expect(mid, lessThan(30));

    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.camera.rotation, closeTo(0, 1e-9));
    expect(controller.camera.center, center);
    expect(controller.camera.zoom, zoom);
  });

  testWidgets('the reset takes the short way round', (tester) async {
    final controller = await pumpCompass(tester);
    controller.rotate(350);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('map-compass')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controller.camera.rotation, closeTo(360, 1e-9));
  });

  testWidgets('rotation beyond a full turn resets to the nearest multiple', (
    tester,
  ) async {
    final controller = await pumpCompass(tester);
    controller.rotate(725);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('map-compass')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(controller.camera.rotation, closeTo(720, 1e-9));
  });

  testWidgets('a tap with north up leaves the camera alone', (tester) async {
    final controller = await pumpCompass(tester);

    await tester.tap(find.byKey(const ValueKey('map-compass')));
    await tester.pump(const Duration(milliseconds: 400));

    expect(controller.camera.rotation, 0);
  });

  testWidgets('the rose turns about its own centre', (tester) async {
    final controller = await pumpCompass(tester);
    final rose = find.descendant(
      of: find.byKey(const ValueKey('map-compass')),
      matching: find.byType(Icon),
    );
    final hub = tester.getCenter(rose);

    for (final angle in [90.0, 180.0, 270.0]) {
      controller.rotate(angle);
      await tester.pump();
      expect(tester.getCenter(rose).dx, closeTo(hub.dx, 1e-6));
      expect(tester.getCenter(rose).dy, closeTo(hub.dy, 1e-6));
    }
  });

  testWidgets('the compass is announced as a button with a name', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCompass(tester);

    final node = tester.getSemantics(
      find.bySemanticsLabel('Reset map to north'),
    );
    expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    semantics.dispose();
  });

  testWidgets('the N stays clear of the rose at large text', (tester) async {
    await pumpCompass(tester, textScale: 3);

    final button = find.byKey(const ValueKey('map-compass'));
    Rect rectOf(Finder finder) =>
        tester.getRect(find.descendant(of: button, matching: finder));
    final label = rectOf(find.text('N'));
    final rose = rectOf(find.byType(Icon));
    final bounds = tester.getRect(button);

    expect(label.overlaps(rose), isFalse);
    expect(label.top, greaterThanOrEqualTo(bounds.top));
    expect(label.bottom, lessThanOrEqualTo(bounds.bottom));
  });
}
