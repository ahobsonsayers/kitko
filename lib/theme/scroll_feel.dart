import 'package:flutter/material.dart';

/// The friction on every fling in the app. Below Flutter's stock 0.015 the
/// glide lasts longer and travels further. The release speed is unchanged.
const double kFlingFriction = 0.010;

/// Android's fling, a little longer: same deceleration shape, same clamping.
class AppScrollPhysics extends ClampingScrollPhysics {
  const AppScrollPhysics({super.parent});

  @override
  AppScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      AppScrollPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final stock = super.createBallisticSimulation(position, velocity);
    if (stock is! ClampingScrollSimulation) return stock;
    return ClampingScrollSimulation(
      position: position.pixels,
      velocity: velocity,
      friction: kFlingFriction,
      tolerance: toleranceFor(position),
    );
  }
}

/// Puts [AppScrollPhysics] under every scrollable in the app.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const AppScrollPhysics();
}
