import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/api/trackable.dart';

void main() {
  test('a TB code is recognised, trimmed and case-insensitive', () {
    expect(isTrackableCode('TB7VEQH'), isTrue);
    expect(isTrackableCode(' tb7veqh '), isTrue);
  });

  test('other text is not a TB code', () {
    expect(isTrackableCode('TB'), isFalse);
    expect(isTrackableCode('GC7FND1'), isFalse);
    expect(isTrackableCode('Bristol'), isFalse);
    expect(isTrackableCode('TB7VEQHX2'), isFalse);
  });
}
