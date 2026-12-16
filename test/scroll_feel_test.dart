import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/theme/scroll_feel.dart';

void main() {
  /// The distance a simulation covers before it reports done.
  double glide(ScrollPhysics physics, double velocity) {
    final metrics = FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 100000,
      pixels: 50000,
      viewportDimension: 800,
      axisDirection: AxisDirection.down,
      devicePixelRatio: 3,
    );
    final sim = physics.createBallisticSimulation(metrics, velocity)!;
    var t = 0.0;
    while (!sim.isDone(t)) {
      t += 0.001;
    }
    return sim.x(t) - metrics.pixels;
  }

  test('a fling glides further than Flutter stock for the same flick', () {
    final stock = glide(const ClampingScrollPhysics(), 3000);
    final app = glide(const AppScrollPhysics(), 3000);
    expect(app / stock, inInclusiveRange(1.25, 1.6));
  });

  test('a fling into the end of a list is refused', () {
    final metrics = FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 1000,
      pixels: 1000,
      viewportDimension: 800,
      axisDirection: AxisDirection.down,
      devicePixelRatio: 3,
    );
    expect(
      const AppScrollPhysics().createBallisticSimulation(metrics, 3000),
      isNull,
    );
  });

  test('an overscrolled list springs back, not bounces', () {
    final metrics = FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 1000,
      pixels: 1100,
      viewportDimension: 800,
      axisDirection: AxisDirection.down,
      devicePixelRatio: 3,
    );
    expect(
      const AppScrollPhysics().createBallisticSimulation(metrics, 0),
      isA<ScrollSpringSimulation>(),
    );
  });
}
