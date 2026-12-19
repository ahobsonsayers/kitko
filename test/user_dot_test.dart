import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/user_dot.dart';

void main() {
  Future<Color?> dotColour(WidgetTester tester, {required bool locked}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: UserDot(locked: locked)),
        ),
      ),
    );
    final dot = tester.widget<Container>(
      find.byKey(const ValueKey('user-dot')),
    );
    return (dot.decoration as BoxDecoration?)?.color;
  }

  Future<GlobalKey> pumpDot(
    WidgetTester tester, {
    required bool locked,
    double? heading,
    double mapRotation = 0,
  }) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: UserDot(
              locked: locked,
              heading: heading,
              mapRotation: mapRotation,
            ),
          ),
        ),
      ),
    );
    return key;
  }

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
    if (image == null) fail('the dot did not render');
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

  testWidgets('the dot is 16 dp', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: UserDot(locked: true))),
      ),
    );

    expect(
      tester.getSize(find.byKey(const ValueKey('user-dot'))),
      const Size.square(16),
    );
  });

  testWidgets('a locked dot is blue and an unlocked dot is grey', (
    tester,
  ) async {
    expect(await dotColour(tester, locked: false), const Color(0xFF9E9E9E));
    expect(await dotColour(tester, locked: true), const Color(0xFF1E88E5));
  });

  testWidgets('the cone shows only on a locked dot with a heading', (
    tester,
  ) async {
    await pumpDot(tester, locked: true, heading: 90);
    expect(find.byKey(const ValueKey('user-heading-cone')), findsOneWidget);

    await pumpDot(tester, locked: true);
    expect(find.byKey(const ValueKey('user-heading-cone')), findsNothing);

    await pumpDot(tester, locked: false, heading: 90);
    expect(find.byKey(const ValueKey('user-heading-cone')), findsNothing);
  });

  testWidgets('the cone turns with heading and map rotation', (tester) async {
    Future<double> angleFor(double heading, double mapRotation) async {
      await pumpDot(
        tester,
        locked: true,
        heading: heading,
        mapRotation: mapRotation,
      );
      final m = tester
          .widget<Transform>(find.byKey(const ValueKey('user-heading-cone')))
          .transform
          .storage;
      return math.atan2(m[1], m[0]);
    }

    expect(await angleFor(90, 0), closeTo(math.pi / 2, 1e-6));
    expect(await angleFor(90, 30), closeTo(120 * math.pi / 180, 1e-6));
    expect(await angleFor(0, 90), closeTo(math.pi / 2, 1e-6));
  });

  testWidgets('the dot stays 16 dp and centred while the cone turns', (
    tester,
  ) async {
    await pumpDot(tester, locked: true, heading: 90);

    final dot = find.byKey(const ValueKey('user-dot'));
    final whole = find.byType(UserDot);
    expect(tester.getSize(dot), const Size.square(16));
    expect(tester.getCenter(dot), tester.getCenter(whole));
  });

  testWidgets('the dot lets taps through to the map', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
              ),
            ),
            const Center(child: UserDot(locked: true, heading: 0)),
          ],
        ),
      ),
    );

    await tester.tapAt(tester.getCenter(find.byType(UserDot)));
    expect(taps, 1);
  });

  testWidgets('the cone fades toward its outer edge', (tester) async {
    final key = await pumpDot(tester, locked: true, heading: 0);
    final near = await pixelAt(tester, key, 48, 30);
    final far = await pixelAt(tester, key, 48, 8);
    expect(near.a, greaterThan(far.a));
    expect(far.a, greaterThan(0.005));
  });

  testWidgets('the cone points up and turns to the heading', (tester) async {
    final up = await pumpDot(tester, locked: true, heading: 0);
    final above = await pixelAt(tester, up, 48, 24);
    final below = await pixelAt(tester, up, 48, 72);
    expect(above.a, greaterThan(0.05));
    expect(below.a, lessThan(0.05));

    final right = await pumpDot(tester, locked: true, heading: 90);
    final east = await pixelAt(tester, right, 72, 48);
    final north = await pixelAt(tester, right, 48, 24);
    expect(east.a, greaterThan(0.05));
    expect(north.a, lessThan(0.05));
  });
}
