import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared motion values for the app's small, deliberate feedback animations.
abstract final class AppMotion {
  static const quick = Duration(milliseconds: 150);
  static const standard = Duration(milliseconds: 220);
  static const emphasized = Duration(milliseconds: 320);
  static const welcome = Duration(milliseconds: 850);

  static const ease = Curves.easeOutCubic;
  static const spring = Cubic(0.2, 0.9, 0.3, 1.04);

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration durationOf(BuildContext context, Duration base) =>
      reduced(context) ? Duration.zero : base;

  static AnimationStyle sheetStyle(BuildContext context) => reduced(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(duration: standard, reverseDuration: quick);

  static void selectionHaptic() => HapticFeedback.selectionClick();

  static void successHaptic() => HapticFeedback.lightImpact();
}
