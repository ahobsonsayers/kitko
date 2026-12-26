import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/search/search_history_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final store = SharedPreferencesSearchHistoryStore();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('save then read round-trips terms in order', () async {
    await store.save(['Bristol', 'GC9XKQ1']);

    expect(await store.read(), ['Bristol', 'GC9XKQ1']);
  });

  test('malformed stored values read as empty', () async {
    for (final raw in [
      'not json',
      '{}',
      jsonEncode([1, null, {}]),
    ]) {
      SharedPreferences.setMockInitialValues({'search.history': raw});

      expect(await store.read(), isEmpty, reason: raw);
    }
  });

  test(
    'read trims, drops blanks, dedupes ignoring case and caps at ten',
    () async {
      final raw = [
        '  Bristol  ',
        '',
        '   ',
        'bristol',
        ...List.generate(12, (i) => 'term${i + 1}'),
      ];
      SharedPreferences.setMockInitialValues({
        'search.history': jsonEncode(raw),
      });

      expect(await store.read(), [
        'Bristol',
        for (var i = 1; i <= 9; i++) 'term$i',
      ]);
    },
  );

  test('clear removes stored terms', () async {
    await store.save(['Bristol']);
    await store.clear();

    expect(await store.read(), isEmpty);
  });

  test('rememberSearchTerm trims and moves a term to the front', () {
    expect(rememberSearchTerm(['Clifton', 'Bristol'], '  bristol  '), [
      'bristol',
      'Clifton',
    ]);
  });

  test('rememberSearchTerm ignores a blank term', () {
    expect(rememberSearchTerm(['Bristol'], '   '), ['Bristol']);
  });

  test('rememberSearchTerm caps at ten', () {
    final terms = [for (var i = 1; i <= 10; i++) 't$i'];

    final result = rememberSearchTerm(terms, 't11');

    expect(result, ['t11', for (var i = 1; i <= 9; i++) 't$i']);
  });

  test(
    'suggestSearchTerms matches case-insensitive substrings in stored order',
    () {
      const terms = ['GC9XKQ1', 'Bristol', 'Clifton', 'Bristol Old Vic'];

      expect(suggestSearchTerms(terms, 'XK'), ['GC9XKQ1']);
      expect(suggestSearchTerms(terms, 'BRIS'), ['Bristol', 'Bristol Old Vic']);
      expect(suggestSearchTerms(terms, ''), isEmpty);
    },
  );

  test('suggestSearchTerms omits the exact term ignoring case', () {
    expect(suggestSearchTerms(['Bristol', 'Bristol Old Vic'], 'bristol'), [
      'Bristol Old Vic',
    ]);
  });
}
