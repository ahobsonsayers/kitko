import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/widgets/in_place_switcher.dart';

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int value = 0;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: () => setState(() => value++),
        child: Text('count $value'),
      ),
    );
  }
}

void main() {
  testWidgets('switching pages preserves each child state', (tester) async {
    var index = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => index = 1 - index),
                  child: const Text('switch'),
                ),
                Expanded(
                  child: InPlaceSwitcher(
                    index: index,
                    children: const [
                      _Counter(),
                      Center(child: Text('two')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('count 0'));
    await tester.pump();
    expect(find.text('count 1'), findsOneWidget);

    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();

    expect(find.text('count 1'), findsOneWidget);
  });

  testWidgets('inactive pages are offstage and absent from semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InPlaceSwitcher(
            index: 1,
            children: const [
              Center(child: Text('one')),
              Center(child: Text('two')),
            ],
          ),
        ),
      ),
    );

    expect(find.text('one'), findsNothing);
    expect(find.text('one', skipOffstage: false), findsOneWidget);
    expect(find.text('two'), findsOneWidget);
    expect(find.bySemanticsLabel('one'), findsNothing);
    expect(find.bySemanticsLabel('two'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the previous page is offstage immediately after a switch', (
    tester,
  ) async {
    var index = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => index = 1 - index),
                  child: const Text('switch'),
                ),
                Expanded(
                  child: InPlaceSwitcher(
                    index: index,
                    children: const [
                      Center(child: Text('one')),
                      Center(child: Text('two')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('switch'));
    await tester.pump();

    expect(find.text('one'), findsNothing);
    expect(find.text('one', skipOffstage: false), findsOneWidget);
    expect(find.text('two'), findsOneWidget);

    await tester.tap(find.text('switch'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('one'), findsOneWidget);
    expect(find.text('two'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('revisiting a page animates it in again', (tester) async {
    var index = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => index = 1 - index),
                  child: const Text('switch'),
                ),
                Expanded(
                  child: InPlaceSwitcher(
                    index: index,
                    children: const [
                      Center(child: Text('one')),
                      Center(child: Text('two')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('switch'));
    await tester.pump();

    final fade = tester.widget<FadeTransition>(
      find
          .descendant(
            of: find.byKey(const ValueKey('in-place-page-0')),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, lessThan(1));
    await tester.pumpAndSettle();
    expect(fade.opacity.value, 1);
  });

  testWidgets('page swap skips animation when animations are off', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: InPlaceSwitcher(
              index: 0,
              children: const [
                Center(child: Text('one')),
                Center(child: Text('two')),
              ],
            ),
          ),
        ),
      ),
    );

    final page = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey('in-place-page-0')),
    );
    expect(page.duration, Duration.zero);
  });
}
