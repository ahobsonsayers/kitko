import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/log/log_photo_grid.dart';

import 'support/tiny_png.dart';

void main() {
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  LogPhotoGrid grid({
    int count = 1,
    bool named = false,
    bool atLimit = false,
    VoidCallback? onAdd,
    ValueChanged<int>? onEdit,
    ValueChanged<int>? onRemove,
  }) => LogPhotoGrid(
    photos: [
      for (var index = 0; index < count; index++)
        LogPhotoTile(
          bytes: kTinyPng,
          name: named && index == 0 ? 'Red Bug' : '',
        ),
    ],
    onAdd: onAdd ?? () {},
    onEdit: onEdit ?? (_) {},
    onRemove: onRemove ?? (_) {},
    atLimit: atLimit,
  );

  testWidgets('a chosen photo is a square tile with a remove action', (
    tester,
  ) async {
    await tester.pumpWidget(host(grid()));

    expect(find.byType(Image), findsOneWidget);
    expect(find.byTooltip('Remove photo'), findsOneWidget);
    expect(find.text('Add photo'), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<ResizeImage>());
    expect(
      (image.image as ResizeImage).width,
      (96 * tester.view.devicePixelRatio).round(),
    );
  });

  testWidgets('a photo with a name carries the pencil badge', (tester) async {
    await tester.pumpWidget(host(grid(named: true)));

    expect(find.byIcon(Icons.edit), findsOneWidget);
  });

  testWidgets('the tile edit action is labelled for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(grid()));

    expect(find.bySemanticsLabel('Edit photo details'), findsOneWidget);

    handle.dispose();
  });

  testWidgets('tapping a tile edits it and the remove button removes it', (
    tester,
  ) async {
    final edits = <int>[];
    final removals = <int>[];
    await tester.pumpWidget(
      host(grid(onEdit: edits.add, onRemove: removals.add)),
    );

    await tester.tap(find.byKey(const ValueKey('photo-0')));
    await tester.tap(find.byTooltip('Remove photo'));

    expect(edits, [0]);
    expect(removals, [0]);
  });

  testWidgets('the remove target is 48 dp and reaches to the tile corner', (
    tester,
  ) async {
    final edits = <int>[];
    final removals = <int>[];
    await tester.pumpWidget(
      host(grid(onEdit: edits.add, onRemove: removals.add)),
    );

    final target = find.byKey(const ValueKey('remove-photo-0'));
    final size = tester.getSize(target);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    final tile = tester.getRect(find.byKey(const ValueKey('photo-0')));
    await tester.tapAt(tile.topLeft + const Offset(52, 8));
    await tester.pump();

    expect(edits, isEmpty);
    expect(removals, [0]);
  });

  testWidgets('a photo with an empty url shows a placeholder', (tester) async {
    await tester.pumpWidget(
      host(
        LogPhotoGrid(
          photos: const [LogPhotoTile(url: '')],
          onAdd: () {},
          onEdit: (_) {},
          onRemove: (_) {},
          atLimit: false,
        ),
      ),
    );

    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });

  testWidgets('the tenth photo disables Add', (tester) async {
    var adds = 0;
    await tester.pumpWidget(
      host(grid(count: 10, atLimit: true, onAdd: () => adds++)),
    );

    expect(find.text('10 photos is the limit'), findsOneWidget);
    expect(find.text('Add photo'), findsNothing);
    expect(adds, 0);
  });

  testWidgets('the Add tile grows for its label at 2x text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(host(grid()));

    final add = tester.getRect(find.byKey(const ValueKey('add-photo')));
    final label = tester.getRect(find.text('Add photo'));

    expect(add.height, greaterThan(96));
    expect(add.contains(label.topLeft), isTrue);
    expect(add.bottom, greaterThan(label.bottom));
  });
}
