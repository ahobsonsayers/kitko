import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/log_kind.dart';
import 'package:kitko/log/log_type.dart';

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

  test('found types and the shared find id set agree', () {
    final findIds = {
      for (final type in LogType.all.values)
        if (type.isFind) type.id,
    };
    expect(findIds, findLogTypeIds);
  });

  test('legacy names take the kind of their current label', () {
    const legacyLabels = {
      'Needs maintenance': 'Report a problem',
      'Owner attention requested': 'Report a problem',
      'Needs archived': 'Reviewer attention',
      'Reviewer attention requested': 'Reviewer attention',
    };
    for (final MapEntry(key: legacy, value: label) in legacyLabels.entries) {
      expect(
        LogType.fromName(legacy)?.kind,
        LogType.fromName(label)?.kind,
        reason: legacy,
      );
    }
  });

  test('the site names find their types', () {
    for (final (name, id) in <(String, int?)>[
      ('Found it', 2),
      ("Didn't find it", 3),
      ('Write note', 4),
      ('Needs maintenance', 45),
      ('Owner attention requested', 45),
      ('Reviewer attention requested', 7),
      ('Needs Maintenance', 45),
      ('Owner Maintenance', 46),
      ('Webcam Photo Taken', 11),
      ('Temporarily Disable Listing', 22),
      ('Didn\u2019t find it', 3),
      ('Something new', null),
    ]) {
      expect(LogType.fromName(name)?.id, id, reason: name);
    }
  });

  test('the problem tile reads as the job', () {
    expect(LogType.of(45)!.label, 'Report a problem');
  });

  test('type 7 folds into the report tile when 45 is offered', () {
    final withReport = LogType.tiles(LogType.selectable([2, 3, 45, 7]));
    expect(withReport.map((t) => t.id), [2, 3, 45]);

    final alone = LogType.tiles(LogType.selectable([2, 3, 7]));
    expect(alone.map((t) => t.id), [2, 3, 7]);
  });

  test('owner-only types are marked', () {
    for (final id in [5, 12, 22, 23, 24, 25, 46]) {
      expect(LogType.isOwnerOnly(id), isTrue, reason: 'id $id');
    }
    for (final id in [2, 3, 4, 7, 45, 18, 74]) {
      expect(LogType.isOwnerOnly(id), isFalse, reason: 'id $id');
    }
  });

  test('the site title-cases names the table spells in sentence case', () {
    expect(LogType.fromName('Needs Maintenance')?.id, 45);
    expect(LogType.fromName('Owner Maintenance')?.id, 46);
    expect(LogType.fromName('Webcam Photo Taken')?.id, 11);
    expect(LogType.fromName('Temporarily Disable Listing')?.id, 22);
    expect(LogType.fromName('Didn\u2019t find it')?.id, 3);
  });
}
