import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart' hide Cache;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/map/cache_pin.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

void main() {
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

  /// A rendered pin on its own RepaintBoundary, for pixel probes.
  Future<GlobalKey> pumpPin(
    WidgetTester tester, {
    bool selected = false,
  }) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: CachePin(typeId: 2, selected: selected),
          ),
        ),
      ),
    );
    return key;
  }

  test('common type ids map to their glyphs', () {
    expect(pinStyleFor(2).icon, PhosphorIconsFill.cube);
    expect(pinStyleFor(3).asset, 'assets/icons/multi.svg');
    expect(pinStyleFor(8).icon, PhosphorIconsFill.question);
    expect(pinStyleFor(6).icon, PhosphorIconsFill.chatTeardrop);
    expect(pinStyleFor(13).icon, PhosphorIconsFill.recycle);
    expect(pinStyleFor(137).icon, PhosphorIconsFill.globeHemisphereWest);
    expect(pinStyleFor(1858).icon, PhosphorIconsFill.compass);
    expect(pinStyleFor(453).icon, TablerIcons.circle_letter_m_filled);
    expect(pinStyleFor(7005).icon, TablerIcons.circle_letter_g_filled);
  });

  test('every known type has a glyph and a description', () {
    final fallback = pinStyleFor(null);
    for (final MapEntry(key: id, value: type) in Cache.types.entries) {
      expect(pinStyleFor(id), isNot(fallback), reason: 'type $id');
      expect(type.description, isNotEmpty, reason: 'type $id');
    }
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
    expect(unknown.icon, PhosphorIconsFill.dotsThree);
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
    final decoration = box.decoration as BoxDecoration;
    final scheme = Theme.of(tester.element(find.byType(ClusterPin)))
        .colorScheme;
    expect(decoration.color, scheme.surface, reason: 'a quiet disc');
    expect(
      decoration.border?.top.color,
      pinStyleFor(8).color,
      reason: 'the type colour is the ring',
    );
  });

  testWidgets('a found pin shows the smiley badge, not the sad face', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: CachePin(typeId: 2, userFound: true)),
      ),
    );

    expect(find.byIcon(PhosphorIconsFill.smiley), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.smileySad), findsNothing);
    expect(
      tester.widget<Icon>(find.byIcon(PhosphorIconsFill.smiley)).color,
      foundFaceColor,
    );
  });

  testWidgets('a DNF pin shows the red sad-face badge', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: CachePin(typeId: 2, userDidNotFind: true)),
      ),
    );

    expect(find.byIcon(PhosphorIconsFill.smileySad), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.smiley), findsNothing);
    expect(
      tester.widget<Icon>(find.byIcon(PhosphorIconsFill.smileySad)).color,
      dnfFaceColor,
    );
  });

  testWidgets('a premium pin shows the crown badge', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: CachePin(typeId: 2, premiumOnly: true)),
      ),
    );

    expect(find.byIcon(PhosphorIconsFill.crown), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.lock), findsNothing);
    expect(tester.getSize(find.byType(PremiumMark)), const Size(14, 14));
  });

  testWidgets('a logged premium pin keeps its status face', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: CachePin(typeId: 2, premiumOnly: true, userFound: true),
        ),
      ),
    );

    expect(find.byIcon(PhosphorIconsFill.smiley), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.crown), findsNothing);
  });

  test('the face badge scales with the glyph, 11 to 14dp', () {
    expect(StatusFace.sizeFor(18), 11);
    expect(StatusFace.sizeFor(24), 12);
    expect(StatusFace.sizeFor(28), 14);
    expect(StatusFace.sizeFor(48), 14);
  });

  testWidgets('a pin keeps its 14dp badge', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: CachePin(typeId: 2, userDidNotFind: true)),
      ),
    );

    expect(tester.getSize(find.byType(StatusFace)), const Size(14, 14));
  });

  testWidgets('an unknown status pin has no badge', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: CachePin(typeId: 2))),
    );

    expect(find.byIcon(PhosphorIconsFill.smiley), findsNothing);
    expect(find.byIcon(PhosphorIconsFill.smileySad), findsNothing);
  });

  testWidgets('a cluster bubble fits three digits', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: ClusterPin(count: 128, typeId: 2))),
    );

    expect(find.text('128'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('multi uses the committed three-cube asset', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: CachePin(typeId: 3))),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets('the multi asset decodes as an SVG', (tester) async {
    final picture = await vg.loadPicture(
      const SvgAssetLoader('assets/icons/multi.svg'),
      null,
    );

    expect(picture.size, const Size(24, 24));
    picture.picture.dispose();
  });

  testWidgets('the pin is 34 by 38dp, in a 48dp tap box', (tester) async {
    await pumpPin(tester);
    expect(tester.getSize(find.byType(CachePin)), const Size(34, 38));
  });

  testWidgets('the tail reaches the box bottom, so the tip is the anchor', (
    tester,
  ) async {
    final key = await pumpPin(tester);
    // The probe rows assume this box: the point ends on the box bottom, which
    // the marker's top-anchored box puts on the cache's coordinate.
    expect(tester.getSize(find.byType(CachePin)), const Size(34, 38));
    expect((await pixelAt(tester, key, 17, 37)).a, greaterThan(0.3));
    expect((await pixelAt(tester, key, 2, 37)).a, lessThan(0.05));
  });

  testWidgets('the outline runs round the tail, white or selected red', (
    tester,
  ) async {
    final plain = await pumpPin(tester);
    final rim = await pixelAt(tester, plain, 14, 30);
    expect(rim.r, greaterThan(0.7));
    expect(rim.b, greaterThan(0.7));
    expect(await pixelAt(tester, plain, 17, 30), pinStyleFor(2).color);

    final selected = await pumpPin(tester, selected: true);
    final red = await pixelAt(tester, selected, 12, 30);
    expect(red.r, greaterThan(0.6));
    expect(red.g, lessThan(0.5));
  });

  testWidgets('the logo pin is red with a 3dp primary outline', (tester) async {
    final key = GlobalKey();
    const red = Color(0xFFD32F2F);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF388E3C)),
        ),
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: const PinMark(
              height: 196,
              color: red,
              child: SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );

    expect(await pixelAt(tester, key, 87, 72), red);
    final rim = await pixelAt(tester, key, 14, 72);
    expect(rim.g, greaterThan(rim.r));
    expect(rim.a, greaterThan(0.5));
    expect((await pixelAt(tester, key, 1, 72)).a, lessThan(0.05));
  });

  testWidgets('only the selected pin draws the red ring', (tester) async {
    final plain = await pixelAt(tester, await pumpPin(tester), 1, 14);
    final selected = await pixelAt(
      tester,
      await pumpPin(tester, selected: true),
      1,
      14,
    );

    expect(selected.r, greaterThan(0.7));
    expect(selected.g, lessThan(0.5));
    expect(plain.r, lessThan(0.5));
  });
}
