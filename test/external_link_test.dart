import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/widgets/external_link.dart';

void main() {
  final uri = Uri.parse('https://example.com');

  Future<BuildContext> pumpContext(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (childContext) {
              context = childContext;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return context;
  }

  testWidgets('reports a refused launch', (tester) async {
    final context = await pumpContext(tester);

    await openExternalUrl(context, uri, open: (_) async => false);
    await tester.pump();

    expect(find.text('Could not open the link'), findsOneWidget);
  });

  testWidgets('reports a failed launch', (tester) async {
    final context = await pumpContext(tester);

    await openExternalUrl(
      context,
      uri,
      open: (_) async => throw Exception('no browser'),
      failure: 'No map app found',
    );
    await tester.pump();

    expect(find.text('No map app found'), findsOneWidget);
  });

  testWidgets('shows nothing when the launch succeeds', (tester) async {
    final context = await pumpContext(tester);

    await openExternalUrl(context, uri, open: (_) async => true);
    await tester.pump();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a disposed context does not throw', (tester) async {
    final context = await pumpContext(tester);
    await tester.pumpWidget(const SizedBox());

    expect(context.mounted, isFalse);
    await expectLater(
      openExternalUrl(context, uri, open: (_) async => false),
      completes,
    );
  });
}
