import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache.dart';
import 'package:kitko/map/cache_filter.dart';
import 'package:kitko/map/cache_filter_sheet.dart';
import 'package:kitko/widgets/compact_dialog.dart';

void main() {
  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> openTypeDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('filter-cache-type')));
    await tester.pumpAndSettle();
  }

  Future<void> applyTypeDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('filter-type-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();
  }

  Future<void> openFilter(
    WidgetTester tester, {
    required ValueChanged<CacheFilter?> onResult,
    CacheFilter current = const CacheFilter(),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                key: const ValueKey('open-filter'),
                onPressed: () async {
                  onResult(
                    await showCacheFilterSheet(context, current: current),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-filter')));
    await tester.pumpAndSettle();
  }

  testWidgets('the sheet shows only the requested filter rows', (tester) async {
    await openFilter(tester, onResult: (_) {});

    expect(find.byKey(const ValueKey('filter-cache-type')), findsOneWidget);
    final difficulty = tester.widget<RangeSlider>(
      find.byKey(const ValueKey('filter-difficulty-range')),
    );
    expect(difficulty.min, 1);
    expect(difficulty.max, 5);
    expect(difficulty.divisions, 8);
    final terrain = tester.widget<RangeSlider>(
      find.byKey(const ValueKey('filter-terrain-range')),
    );
    expect(terrain.min, 1);
    expect(terrain.max, 5);
    expect(terrain.divisions, 8);
    for (final key in [
      'filter-status-active',
      'filter-status-disabled',
      'filter-status-archived',
      'filter-found-all',
      'filter-found-yes',
      'filter-found-no',
      'filter-premium-all',
      'filter-premium-yes',
      'filter-premium-no',
      'filter-clear',
      'filter-apply',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    expect(find.textContaining('Offline'), findsNothing);
    expect(find.text('Owned'), findsNothing);
  });

  testWidgets('selected type tiles carry a check mark', (tester) async {
    usePhone(tester);
    await openFilter(tester, onResult: (_) {});
    await openTypeDialog(tester);

    final tile = find.byKey(const ValueKey('filter-type-2'));
    expect(
      find.descendant(of: tile, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    await tester.tap(tile);
    await tester.pump();
    expect(
      find.descendant(of: tile, matching: find.byIcon(Icons.check)),
      findsNothing,
    );
  });

  testWidgets('selecting a type tile keeps the label weight unchanged', (
    tester,
  ) async {
    usePhone(tester);
    await openFilter(tester, onResult: (_) {});
    await openTypeDialog(tester);

    Text labelOf(String key) => tester.widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Text),
      ),
    );
    final selected = labelOf('filter-type-2');
    final unselected = labelOf('filter-type-6');
    final before = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('filter-type-2')),
        matching: find.byType(Text),
      ),
    );
    expect(selected.style?.fontWeight, unselected.style?.fontWeight);

    await tester.tap(find.byKey(const ValueKey('filter-type-2')));
    await tester.pump();
    expect(
      labelOf('filter-type-2').style?.fontWeight,
      labelOf('filter-type-6').style?.fontWeight,
    );
    expect(
      tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('filter-type-2')),
          matching: find.byType(Text),
        ),
      ),
      before,
    );
  });

  testWidgets('cache type tiles expose one accessible tap target', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    usePhone(tester);
    await openFilter(tester, onResult: (_) {});
    await openTypeDialog(tester);

    expect(
      tester.getSemantics(find.byKey(const ValueKey('filter-type-2'))),
      isSemantics(
        label: 'Traditional Cache',
        isButton: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    expect(find.bySemanticsLabel('Traditional Cache'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the cache type dialog fits all types at chip height', (
    tester,
  ) async {
    usePhone(tester);
    await openFilter(tester, onResult: (_) {});
    final chipHeight = tester
        .getSize(find.byKey(const ValueKey('filter-found-yes')))
        .height;
    await openTypeDialog(tester);

    final gridFinder = find.byKey(const ValueKey('filter-type-grid'));
    final grid = tester.widget<GridView>(gridFinder);
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 2);
    expect(delegate.mainAxisSpacing, 4);
    expect(delegate.crossAxisSpacing, 6);
    expect(
      tester.getSize(find.byKey(const ValueKey('filter-type-2'))).height,
      chipHeight,
    );
    expect(find.text('Traditional Cache'), findsOneWidget);
    expect(find.text('Traditional Cache (1)'), findsNothing);
    expect(find.text('Unknown (Mystery)'), findsOneWidget);
    expect(find.text('Event Cache'), findsOneWidget);
    expect(find.byKey(const ValueKey('filter-type-7005')), findsOneWidget);
    final scroll = tester.state<ScrollableState>(
      find.descendant(of: gridFinder, matching: find.byType(Scrollable)),
    );
    expect(scroll.position.maxScrollExtent, 0);
    expect(
      find.byKey(const ValueKey('filter-select-all-types')),
      findsOneWidget,
    );

    final card = tester.getRect(
      find.byWidgetPredicate(
        (widget) => widget is Material && widget.type == MaterialType.card,
      ),
    );
    final title = tester.getRect(
      find.descendant(
        of: find.byType(CompactDialog),
        matching: find.text('Cache Type'),
      ),
    );
    expect(title.height, lessThanOrEqualTo(24));
    expect(card.width, lessThanOrEqualTo(316));
    expect(tester.getRect(gridFinder).width, 280);
  });

  testWidgets('type selection returns the remaining ids', (tester) async {
    usePhone(tester);
    CacheFilter? result;
    await openFilter(tester, onResult: (value) => result = value);
    await openTypeDialog(tester);
    await tester.tap(find.byKey(const ValueKey('filter-type-6')));
    await tester.pump();
    await applyTypeDialog(tester);

    expect(result, isNotNull);
    expect(result!.typeIds, isNotNull);
    expect(result!.typeIds!.contains(6), isFalse);
    expect(result!.typeIds!.contains(2), isTrue);
  });

  testWidgets('deselect all clears every selected type', (tester) async {
    usePhone(tester);
    CacheFilter? result;
    await openFilter(tester, onResult: (value) => result = value);
    await openTypeDialog(tester);
    await tester.tap(find.byKey(const ValueKey('filter-deselect-all-types')));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('filter-type-2')),
        matching: find.byIcon(Icons.check),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('filter-type-8')),
        matching: find.byIcon(Icons.check),
      ),
      findsNothing,
    );
    await applyTypeDialog(tester);

    expect(result, isNotNull);
    expect(result!.typeIds, isEmpty);
  });

  testWidgets('select all normalizes the type selection to all', (
    tester,
  ) async {
    usePhone(tester);
    CacheFilter? result;
    await openFilter(tester, onResult: (value) => result = value);
    await openTypeDialog(tester);
    await tester.tap(find.byKey(const ValueKey('filter-type-6')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-select-all-types')));
    await tester.pump();
    await applyTypeDialog(tester);

    expect(result, isNotNull);
    expect(result!.typeIds, isNull);
  });

  testWidgets('Found Yes is returned and Apply closes the sheet', (
    tester,
  ) async {
    CacheFilter? result;
    var called = false;
    await openFilter(
      tester,
      onResult: (value) {
        called = true;
        result = value;
      },
    );
    await tester.tap(find.byKey(const ValueKey('filter-found-yes')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();

    expect(called, isTrue);
    expect(result!.found, CacheFoundFilter.yes);
    expect(find.byKey(const ValueKey('filter-apply')), findsNothing);
  });

  testWidgets('the difficulty slider draft is returned', (tester) async {
    CacheFilter? result;
    await openFilter(tester, onResult: (value) => result = value);
    final slider = tester.widget<RangeSlider>(
      find.byKey(const ValueKey('filter-difficulty-range')),
    );
    slider.onChanged!(const RangeValues(2, 4));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();

    expect(result!.minDifficulty, 2);
    expect(result!.maxDifficulty, 4);
  });

  testWidgets('Clear resets the draft and keeps the sheet open', (
    tester,
  ) async {
    CacheFilter? result;
    await openFilter(tester, onResult: (value) => result = value);
    await tester.tap(find.byKey(const ValueKey('filter-found-yes')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-clear')));
    await tester.pump();

    final all = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('filter-found-all')),
    );
    expect(all.selected, isTrue);
    expect(find.byKey(const ValueKey('filter-apply')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();

    expect(result!.found, CacheFoundFilter.all);
    expect(result!.typeIds, isNull);
    expect(result!.minDifficulty, 1);
    expect(result!.maxDifficulty, 5);
    expect(result!.minTerrain, 1);
    expect(result!.maxTerrain, 5);
    expect(result!.statuses, {
      CacheStatus.active,
      CacheStatus.disabled,
      CacheStatus.archived,
    });
  });

  testWidgets('dismissing the sheet returns null', (tester) async {
    CacheFilter? result;
    var called = false;
    await openFilter(
      tester,
      onResult: (value) {
        called = true;
        result = value;
      },
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(called, isTrue);
    expect(result, isNull);
    expect(find.byKey(const ValueKey('filter-apply')), findsNothing);
  });

  testWidgets('status and Premium chips are returned', (tester) async {
    CacheFilter? result;
    await openFilter(tester, onResult: (value) => result = value);
    await tester.tap(find.byKey(const ValueKey('filter-status-active')));
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('filter-premium-yes')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-premium-yes')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-apply')));
    await tester.pumpAndSettle();

    expect(result!.statuses.contains(CacheStatus.active), isFalse);
    expect(result!.statuses.contains(CacheStatus.disabled), isTrue);
    expect(result!.statuses.contains(CacheStatus.archived), isTrue);
    expect(result!.premium, CachePremiumFilter.premiumOnly);
  });
}
