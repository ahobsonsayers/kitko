import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/cache_help.dart';

void main() {
  const body =
      'A waypoint is an extra place the owner points you to: parking, a '
      'trailhead, or one stage of a multi-cache. It is not the cache\'s own '
      'pin. For a mystery, the final is often one of these.';

  testWidgets('the help dialog is compact and closes cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: CacheHelpButton(title: 'Waypoints', body: body),
          ),
        ),
      ),
    );

    final helpButton = tester.getSize(find.byType(IconButton));
    expect(helpButton.width, greaterThanOrEqualTo(48));
    expect(helpButton.height, greaterThanOrEqualTo(48));

    await tester.tap(find.byIcon(Icons.help_outline));
    await tester.pumpAndSettle();

    final title = tester.getRect(find.text('Waypoints'));
    final bodyRect = tester.getRect(find.text(body));
    final close = tester.getRect(find.text('Close'));
    expect(title.height, lessThanOrEqualTo(24));
    expect(close.top - bodyRect.bottom, lessThanOrEqualTo(20));

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Waypoints'), findsNothing);
    expect(find.text(body), findsNothing);
  });
}
