import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/log_page_parser.dart';

void main() {
  final page = File('test/fixtures/log_page.html').readAsStringSync();

  test('reads the types, the count and the first trackables', () {
    final info = parseLogFormInfo(page)!;
    expect(info.logTypes, [2, 3, 4, 45, 47]);
    expect(info.totalTrackables, 21);
    expect(info.trackables.single.referenceCode, 'TB123');
    expect(info.trackables.single.name, 'Red Bug ] One');
  });

  test('an empty type list is an empty form, not a failure', () {
    final info = parseLogFormInfo(
      '<script>{"logTypes":[],"totalTrackables":0}</script>',
    );
    expect(info, isNotNull);
    expect(info!.logTypes, isEmpty);
  });

  test('a page without the key is a failure', () {
    expect(parseLogFormInfo('<html>sign in</html>'), isNull);
  });

  test('a malformed array is a failure', () {
    expect(parseLogFormInfo('<script>{"logTypes":[{"value":</script>'), isNull);
  });

  test('a missing trackables key is not a failure', () {
    final info = parseLogFormInfo(
      '<script>{"logTypes":[{"value":2}]}</script>',
    )!;
    expect(info.totalTrackables, 0);
    expect(info.trackables, isEmpty);
  });
}
