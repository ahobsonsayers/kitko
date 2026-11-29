import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/cache_details.dart';
import 'package:geocache/map/cache_image_viewer.dart';

const _photos = [
  CacheImage(url: 'https://example.test/1.jpg', caption: 'One'),
  CacheImage(url: 'https://example.test/2.jpg', caption: 'Two'),
  CacheImage(url: 'https://example.test/3.jpg', caption: 'Three'),
];

void main() {
  Future<void> pumpViewer(WidgetTester tester, {int index = 0}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () =>
                    showCacheImages(context, _photos, index: index),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('the viewer opens at the tapped picture and swipes', (
    tester,
  ) async {
    await pumpViewer(tester, index: 1);

    expect(find.text('2 / 3'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.text('3 / 3'), findsOneWidget);
  });

  testWidgets('the viewer closes with its button', (tester) async {
    await pumpViewer(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('open'), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
  });
}
