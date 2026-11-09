import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/cache_pin.dart';

void main() {
  test('common type ids map to their glyphs', () {
    expect(pinStyleFor(2).icon, Icons.inventory_2);
    expect(pinStyleFor(3).icon, Icons.route);
    expect(pinStyleFor(8).icon, Icons.question_mark);
    expect(pinStyleFor(6).icon, Icons.event);
    expect(pinStyleFor(13).icon, Icons.delete_sweep);
    expect(pinStyleFor(137).icon, Icons.public);
    expect(pinStyleFor(1858).icon, Icons.sports_esports);
  });

  test('type groups share their colour', () {
    expect(pinStyleFor(2).color, const Color(0xFF388E3C));
    expect(pinStyleFor(3).color, const Color(0xFFE65100));
    expect(pinStyleFor(8).color, pinStyleFor(5).color);
    expect(pinStyleFor(6).color, pinStyleFor(7005).color);
    expect(pinStyleFor(137).color, pinStyleFor(4).color);
    expect(pinStyleFor(1306).color, pinStyleFor(1853).color);
  });

  test('unknown types share one grey fallback', () {
    final unknown = pinStyleFor(null);
    expect(unknown.icon, Icons.help_outline);
    expect(unknown.color, const Color(0xFF616161));
    expect(pinStyleFor(999999).icon, unknown.icon);
    expect(pinStyleFor(999999).color, unknown.color);
  });

  test('a cluster takes the most common type, ties keeping the first', () {
    expect(dominantTypeId([2, 2, 8]), 2);
    expect(dominantTypeId([8, 2, 2]), 2);
    expect(dominantTypeId([8, 2]), 8);
    expect(dominantTypeId([null, null]), isNull);
    expect(dominantTypeId([null, 6, null]), 6);
    expect(dominantTypeId([]), isNull);
  });

  testWidgets('a cluster bubble is a 40dp count in its type colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: ClusterPin(count: 3, typeId: 8))),
    );

    expect(find.text('3'), findsOneWidget);
    expect(tester.getSize(find.byType(ClusterPin)), const Size(40, 40));

    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(ClusterPin),
        matching: find.byType(DecoratedBox),
      ),
    );
    expect((box.decoration as BoxDecoration).color, pinStyleFor(8).color);
  });

  testWidgets('a cluster bubble fits three digits', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: ClusterPin(count: 128, typeId: 2))),
    );

    expect(find.text('128'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pin shape is 34dp, in a 48dp tap box', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: CachePin(typeId: 2))),
    );

    expect(find.byIcon(Icons.inventory_2), findsOneWidget);
    expect(tester.getSize(find.byType(CachePin)), const Size(34, 34));

    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: CachePin(typeId: 2, selected: true)),
      ),
    );

    expect(find.byIcon(Icons.inventory_2), findsOneWidget);
    expect(tester.getSize(find.byType(CachePin)), const Size(34, 34));
  });

  /// The colour of one pixel of a rendered widget.
  Future<Color> pixelAt(
    WidgetTester tester,
    GlobalKey boundaryKey,
    int x,
    int y,
  ) async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await tester.runAsync(boundary.toImage);
    if (image == null) fail('the pin did not render');
    final data = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final bytes = data!.buffer.asUint8List();
    final offset = (y * image.width + x) * 4;
    return Color.fromARGB(
      bytes[offset + 3],
      bytes[offset],
      bytes[offset + 1],
      bytes[offset + 2],
    );
  }

  testWidgets('only the selected pin draws the red ring', (tester) async {
    Future<Color> leftRimPixel(CachePin pin) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(key: key, child: pin),
          ),
        ),
      );
      return pixelAt(tester, key, 1, 14);
    }

    final plain = await leftRimPixel(const CachePin(typeId: 2));
    final selected = await leftRimPixel(
      const CachePin(typeId: 2, selected: true),
    );

    expect(selected.r, greaterThan(0.7));
    expect(selected.g, lessThan(0.5));
    expect(plain.r, lessThan(0.5));
  });
}
