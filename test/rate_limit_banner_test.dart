import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/rate_limit_banner.dart';

void main() {
  Future<void> pumpBanner(WidgetTester tester, VoidCallback onTap) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: RateLimitBanner(onTap: onTap),
          ),
        ),
      ),
    );
  }

  testWidgets('the warning taps through to the explanation', (tester) async {
    var taps = 0;
    await pumpBanner(tester, () => taps++);
    final banner = find.byKey(const ValueKey('rate-limit-banner'));
    expect(banner, findsOneWidget);
    expect(find.text('Rate limited'), findsOneWidget);
    expect(
      tester.getSize(banner).height,
      greaterThanOrEqualTo(48),
      reason: 'the touch target meets the 48 dp floor',
    );
    await tester.tap(banner);
    expect(taps, 1);
  });

  testWidgets('the warning hides itself after five seconds', (tester) async {
    await pumpBanner(tester, () {});
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const ValueKey('rate-limit-banner')), findsNothing);
    expect(find.text('Rate limited'), findsNothing);
  });

  testWidgets('the warning has a screen-reader label', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBanner(tester, () {});
    expect(
      find.bySemanticsLabel('Rate limited — tap for details'),
      findsOneWidget,
    );
    semantics.dispose();
  });
}
