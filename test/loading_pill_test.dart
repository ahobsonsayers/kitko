import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/loading_pill.dart';

void main() {
  Future<void> pumpPill(WidgetTester tester) => tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(body: Center(child: LoadingPill())),
    ),
  );

  testWidgets('a spinner and the word Loading, nothing else', (tester) async {
    await pumpPill(tester);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('loading-pill')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(find.text('Loading'), findsOneWidget);
  });

  testWidgets('it is a compact pill, not a chip', (tester) async {
    await pumpPill(tester);

    final size = tester.getSize(find.byType(LoadingPill));
    expect(size.height, lessThanOrEqualTo(32));
  });

  testWidgets('a screen reader hears it once', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPill(tester);

    expect(find.bySemanticsLabel('Loading caches'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('without a label it is the spinner alone', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: LoadingPill(
              label: null,
              semanticsLabel: 'Finding your location',
              pillKey: 'locating-pill',
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('locating-pill')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('locating-pill')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(find.byType(Text), findsNothing);
    expect(find.bySemanticsLabel('Finding your location'), findsOneWidget);

    final size = tester.getSize(find.byKey(const ValueKey('locating-pill')));
    expect(size.width, size.height, reason: 'a lone spinner sits in a circle');
    handle.dispose();
  });
}
