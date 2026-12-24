import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/theme/motion.dart';

void main() {
  Future<BuildContext> contextWith(
    WidgetTester tester, {
    required bool disableAnimations,
  }) async {
    late BuildContext result;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Builder(
          builder: (context) {
            result = context;
            return const SizedBox();
          },
        ),
      ),
    );
    return result;
  }

  testWidgets('reduced motion collapses durations to zero', (tester) async {
    final normal = await contextWith(tester, disableAnimations: false);
    expect(
      AppMotion.durationOf(normal, AppMotion.standard),
      AppMotion.standard,
    );

    final reduced = await contextWith(tester, disableAnimations: true);
    expect(AppMotion.durationOf(reduced, AppMotion.standard), Duration.zero);
  });

  testWidgets('sheet style uses shared timings and skips when reduced', (
    tester,
  ) async {
    final normal = await contextWith(tester, disableAnimations: false);
    final style = AppMotion.sheetStyle(normal);
    expect(style.duration, AppMotion.standard);
    expect(style.reverseDuration, AppMotion.quick);

    final reduced = await contextWith(tester, disableAnimations: true);
    final none = AppMotion.sheetStyle(reduced);
    expect(none.duration, Duration.zero);
    expect(none.reverseDuration, Duration.zero);
  });

  testWidgets('the two feedback moments send the expected haptics', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    AppMotion.selectionHaptic();
    AppMotion.successHaptic();

    expect(calls.map((call) => call.arguments), [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.lightImpact',
    ]);
  });
}
