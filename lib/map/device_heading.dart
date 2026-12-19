import 'package:flutter_device_compass/flutter_device_compass.dart';

/// Emits the device heading in degrees clockwise from north, or null when the
/// compass cannot give a reliable reading.
typedef HeadingStream = Stream<double?> Function();

const _maxAccuracyDegrees = 20.0;

Stream<double?> deviceHeading() async* {
  bool? hasSensors;
  try {
    hasSensors = await FlutterCompass.hasSensors;
  } on Object {
    return;
  }
  if (hasSensors != true) return;

  final events = FlutterCompass.eventsFor(CompassUpdateOptions.balanced);
  if (events == null) return;

  await for (final event in events) {
    final heading = event.heading;
    final accuracy = event.accuracy;
    if (heading == null ||
        !heading.isFinite ||
        accuracy == null ||
        accuracy < 0 ||
        accuracy > _maxAccuracyDegrees) {
      yield null;
    } else {
      yield heading;
    }
  }
}
