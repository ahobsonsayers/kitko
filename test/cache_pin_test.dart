import 'package:flutter/material.dart';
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

  testWidgets('a pin is a 48dp box, or 52dp when selected', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: CachePin(typeId: 2))),
    );

    expect(find.byIcon(Icons.inventory_2), findsOneWidget);
    expect(tester.getSize(find.byType(CachePin)), const Size(48, 48));

    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: CachePin(typeId: 2, selected: true)),
      ),
    );

    expect(find.byIcon(Icons.inventory_2), findsOneWidget);
    expect(tester.getSize(find.byType(CachePin)), const Size(52, 52));
  });
}
