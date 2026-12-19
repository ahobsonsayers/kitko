import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_device_compass/flutter_device_compass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/device_heading.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methods = MethodChannel('hemanthraj/flutter_compass/methods');
  const events = EventChannel('hemanthraj/flutter_compass');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(FlutterCompass.resetEvents);

  tearDown(() {
    FlutterCompass.resetEvents();
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  });

  test('no compass sensor yields no headings', () async {
    messenger.setMockMethodCallHandler(methods, (call) async {
      if (call.method == 'hasSensors') return false;
      return null;
    });

    await expectLater(deviceHeading(), emitsDone);
  });

  test('a platform error yields no headings', () async {
    messenger.setMockMethodCallHandler(methods, (call) async {
      throw PlatformException(code: 'sensor');
    });

    await expectLater(deviceHeading(), emitsDone);
  });

  test('unreliable compass events yield null and reliable ones pass', () async {
    final listened = Completer<void>();
    late MockStreamHandlerEventSink sink;
    messenger.setMockMethodCallHandler(methods, (call) async {
      if (call.method == 'hasSensors') return true;
      return null;
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (arguments, eventSink) {
          sink = eventSink;
          listened.complete();
        },
      ),
    );

    final values = deviceHeading().take(6).toList();
    await listened.future;

    sink.success(<dynamic>[null, null, 15.0]);
    sink.success(<dynamic>[double.nan, null, 10.0]);
    sink.success(<dynamic>[90.0, null, null]);
    sink.success(<dynamic>[90.0, null, -5.0]);
    sink.success(<dynamic>[90.0, null, 45.0]);
    sink.success(<dynamic>[90.0, null, 20.0]);

    expect(await values, [null, null, null, null, null, 90.0]);
  });
}
