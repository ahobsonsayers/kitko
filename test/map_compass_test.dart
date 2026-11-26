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
  Future<MapController> pumpCompass(WidgetTester tester) async {
    final controller = MapController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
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
    );
    await tester.pump();
    return controller;
  }

  double opacity(WidgetTester tester) => tester
      .widget<Opacity>(find.byKey(const ValueKey('compass-opacity')))
      .opacity;

  bool hidden(WidgetTester tester) => tester
      .widget<IgnorePointer>(find.byKey(const ValueKey('compass-hidden')))
      .ignoring;

  /// Rotates the map off north and waits for the compass to fade in.
  Future<MapController> showCompass(WidgetTester tester) async {
    final controller = await pumpCompass(tester);
    controller.rotate(30);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));
    return controller;
  }

  testWidgets('it waits 150 ms before appearing, then fades over 150 ms', (
    tester,
  ) async {
    final controller = await pumpCompass(tester);

    controller.rotate(30);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 149));
    expect(opacity(tester), 0);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 60));
    expect(opacity(tester), greaterThan(0));
    expect(opacity(tester), lessThan(1));

    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(tester), 1);
  });

  testWidgets('a twist back to north before the wait keeps it hidden', (
    tester,
  ) async {
    final controller = await pumpCompass(tester);

    controller.rotate(30);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    controller.rotate(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(opacity(tester), 0);
  });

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

  testWidgets('the needle is a red north half and a white south half', (
    tester,
  ) async {
    final controller = await pumpCompass(tester);
    controller.rotate(30);
    await tester.pump();

    final needle = tester.widget<CustomPaint>(
      find.byKey(const ValueKey('compass-needle-art')),
    );
    final painter = needle.painter! as CompassNeedlePainter;
    expect(painter.north, const Color(0xFFD32F2F));
    expect(painter.south, Colors.white);
  });

  testWidgets('the compass is gone while north is up', (tester) async {
    final controller = await pumpCompass(tester);

    expect(opacity(tester), 0);
    expect(hidden(tester), isTrue);

    controller.rotate(30);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));

    expect(opacity(tester), 1);
    expect(hidden(tester), isFalse);
  });

  testWidgets('it leaves 150 ms after landing on north, over 150 ms', (
    tester,
  ) async {
    final controller = await showCompass(tester);

    await tester.tap(find.byKey(const ValueKey('map-compass')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(controller.camera.rotation, closeTo(0, 1e-9));
    expect(opacity(tester), 1);

    await tester.pump(const Duration(milliseconds: 149));
    expect(opacity(tester), 1);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 60));
    expect(opacity(tester), lessThan(1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(tester), 0);
  });

  testWidgets('a twist during the linger brings it back', (tester) async {
    final controller = await showCompass(tester);
    await tester.tap(find.byKey(const ValueKey('map-compass')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    controller.rotate(20);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(opacity(tester), 1);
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

  testWidgets('the reset goes to the nearest full turn', (tester) async {
    for (final (from, to) in [(350.0, 360.0), (725.0, 720.0)]) {
      final controller = await pumpCompass(tester);
      controller.rotate(from);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('map-compass')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(controller.camera.rotation, closeTo(to, 1e-9));
    }
  });

  testWidgets('the compass is announced as a button with a name', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await showCompass(tester);

    final node = tester.getSemantics(
      find.bySemanticsLabel('Reset map to north'),
    );
    expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    semantics.dispose();
  });

  testWidgets('a hidden compass is not announced', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCompass(tester);

    expect(find.bySemanticsLabel('Reset map to north'), findsNothing);

    semantics.dispose();
  });
}
