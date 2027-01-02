import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/map/loading_pill.dart';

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

  testWidgets('compact is an exact circle with only the spinner', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: LoadingPill(compact: true))),
      ),
    );

    expect(find.text('Loading'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('loading-pill')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    final size = tester.getSize(find.byKey(const ValueKey('loading-pill')));
    expect(size, const Size(30, 30));
  });

  testWidgets('a screen reader hears it once', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPill(tester);

    expect(find.bySemanticsLabel('Loading caches'), findsOneWidget);
    handle.dispose();
  });
}
