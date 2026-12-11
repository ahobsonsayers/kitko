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

  test("the site's own name finds the type", () {
    expect(LogType.fromName('Found it')?.id, 2);
    expect(LogType.fromName("Didn't find it")?.id, 3);
    expect(LogType.fromName('Write note')?.id, 4);
    expect(LogType.fromName('Needs maintenance')?.id, 45);
    expect(LogType.fromName('Something new'), isNull);
  });

  test('the site title-cases names the table spells in sentence case', () {
    expect(LogType.fromName('Needs Maintenance')?.id, 45);
    expect(LogType.fromName('Owner Maintenance')?.id, 46);
    expect(LogType.fromName('Webcam Photo Taken')?.id, 11);
    expect(LogType.fromName('Temporarily Disable Listing')?.id, 22);
    expect(LogType.fromName('Didn\u2019t find it')?.id, 3);
  });
}
