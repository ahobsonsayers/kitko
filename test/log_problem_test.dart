import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/log/log_problem.dart';

void main() {
  test('every code is unique and the presets write a sentence', () {
    final codes = LogProblem.all.map((problem) => problem.code).toList();

    expect(codes.toSet().length, codes.length);
    for (final problem in LogProblem.all) {
      if (problem.code == 'other' || problem.code == 'archive') {
        expect(problem.sentence, isEmpty, reason: problem.code);
      } else {
        expect(problem.sentence, isNotEmpty, reason: problem.code);
      }
    }
  });

  test('archive posts type 7 and the rest post 45', () {
    for (final problem in LogProblem.all) {
      expect(problem.typeId, problem.archive ? 7 : 45, reason: problem.code);
    }
  });

  test('a preset sentence is recognised, a typed log is not', () {
    for (final problem in LogProblem.all) {
      if (problem.sentence.isEmpty) continue;
      expect(isProblemSentence(problem.sentence), isTrue);
    }

    expect(isProblemSentence('TFTC, quick find'), isFalse);
    expect(isProblemSentence(''), isFalse);
  });

  test('the hint follows the type, and other types have none', () {
    expect(problemHintForType(45), contains('Let the cache owner know'));
    expect(problemHintForType(7), contains('volunteer reviewer'));
    expect(problemHintForType(2), isNull);
  });

  test('byCode finds a reason and ignores an unknown code', () {
    expect(LogProblem.byCode('logWet')?.label, 'Logbook is wet');
    expect(LogProblem.byCode('nope'), isNull);
    expect(LogProblem.byCode(null), isNull);
  });
}
