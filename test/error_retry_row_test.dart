import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/widgets/error_retry_row.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required VoidCallback onRetry,
    VoidCallback? onDismiss,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ErrorRetryRow(
            message: 'Boom',
            onRetry: onRetry,
            onDismiss: onDismiss,
          ),
        ),
      ),
    );
  }

  testWidgets('shows the message and calls onRetry', (tester) async {
    var retried = 0;
    await pump(tester, onRetry: () => retried++);

    expect(find.text('Boom'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    expect(retried, 1);
  });

  testWidgets('hides the dismiss action without a callback', (tester) async {
    await pump(tester, onRetry: () {});

    expect(find.byTooltip('Dismiss'), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
  });

  testWidgets('dismiss calls onDismiss', (tester) async {
    var dismissed = 0;
    await pump(tester, onRetry: () {}, onDismiss: () => dismissed++);

    expect(find.byTooltip('Dismiss'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    expect(dismissed, 1);
  });
}
