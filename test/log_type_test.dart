import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/log/log_type.dart';

void main() {
  test('the site ids the app can name are in the table', () {
    for (final id in [
      2,
      3,
      4,
      5,
      7,
      9,
      10,
      11,
      12,
      18,
      22,
      23,
      24,
      25,
      45,
      46,
      47,
      74,
      76,
    ]) {
      expect(LogType.of(id), isNotNull, reason: 'id $id');
      expect(LogType.of(id)!.label, isNotEmpty);
    }
  });

  test('the selectable list drops unknown ids and Update Coordinates', () {
    final types = LogType.selectable([2, 3, 4, 45, 7, 47, 999, 0]);
    expect(types.map((t) => t.id), [2, 3, 4, 45, 7]);
  });

  test('found types and confirming types are marked', () {
    expect(LogType.of(2)!.isFind, isTrue);
    expect(LogType.of(10)!.isFind, isTrue);
    expect(LogType.of(11)!.isFind, isTrue);
    expect(LogType.of(3)!.isFind, isFalse);
    expect(LogType.of(45)!.confirms, isTrue);
    expect(LogType.of(7)!.confirms, isTrue);
    expect(LogType.of(5)!.confirms, isTrue);
  });
}
