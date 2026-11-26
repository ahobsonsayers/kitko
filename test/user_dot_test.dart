import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/user_dot.dart';

void main() {
  testWidgets('the dot is 16 dp and says nothing', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: UserDot())));

    expect(
      tester.getSize(find.byKey(const ValueKey('user-dot'))),
      const Size.square(16),
    );
    expect(
      find.descendant(
        of: find.byType(UserDot),
        matching: find.byType(Semantics),
      ),
      findsNothing,
    );
  });
}
