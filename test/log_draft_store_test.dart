import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/log_models.dart';
import 'package:kitko/log/log_draft_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final store = SharedPreferencesLogDraftStore();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  SavedLogDraft draft() => SavedLogDraft(
    typeId: 3,
    date: DateTime(2026, 11, 1, 12),
    markdown: 'TFTC',
    favorite: true,
    trackables: const {'TB1': TrackableActionKind.visit},
    problem: 'logWet',
  );

  test('a draft round-trips', () async {
    await store.write('GC1', draft());

    final read = (await store.read('GC1'))!;

    expect(read.typeId, 3);
    expect(read.date, DateTime(2026, 11, 1, 12));
    expect(read.markdown, 'TFTC');
    expect(read.favorite, isTrue);
    expect(read.trackables, const {'TB1': TrackableActionKind.visit});
    expect(read.problem, 'logWet');
  });

  test('a draft is scoped to the account that wrote it', () async {
    await store.write('GC1', draft(), account: 'ACC-A');

    expect(await store.read('GC1', account: 'ACC-A'), isNotNull);
    expect(await store.read('GC1', account: 'ACC-B'), isNull);
    expect(await store.read('GC1'), isNull);
  });

  test(
    'a legacy draft with no account is hidden from a scoped reader',
    () async {
      await store.write('GC1', draft());

      expect(await store.read('GC1'), isNotNull);
      expect(await store.read('GC1', account: 'ACC-A'), isNull);
    },
  );

  test('a draft without a problem reads null', () async {
    await store.write(
      'GC1',
      SavedLogDraft(
        typeId: 2,
        date: DateTime(2026, 11, 1, 12),
        markdown: 'TFTC',
      ),
    );

    expect((await store.read('GC1'))!.problem, isNull);
  });

  test('a problem that is not a string reads null', () async {
    SharedPreferences.setMockInitialValues({
      'logDraft.GC1': jsonEncode({
        'date': DateTime(2026, 1, 1).toIso8601String(),
        'markdown': '',
        'problem': 45,
      }),
    });

    expect((await store.read('GC1'))!.problem, isNull);
  });

  test('a malformed value reads as null', () async {
    SharedPreferences.setMockInitialValues({'logDraft.GC1': 'not json'});

    expect(await store.read('GC1'), isNull);
  });

  test('a missing draft text reads as null', () async {
    SharedPreferences.setMockInitialValues({
      'logDraft.GC1': jsonEncode({
        'date': DateTime(2026, 1, 1).toIso8601String(),
      }),
    });

    expect(await store.read('GC1'), isNull);
  });

  test('an old rich-text draft keeps its words', () async {
    SharedPreferences.setMockInitialValues({
      'logDraft.GC1': jsonEncode({
        'date': DateTime(2026, 1, 1).toIso8601String(),
        'delta': jsonEncode([
          {'insert': 'Found '},
          {
            'insert': 'it',
            'attributes': {'bold': true},
          },
          {'insert': '\n'},
        ]),
      }),
    });

    final read = (await store.read('GC1'))!;

    expect(read.markdown, 'Found it\n');
  });

  test('clear removes the key', () async {
    await store.write('GC1', draft());
    await store.clear('GC1');

    expect(await store.read('GC1'), isNull);
  });

  test('clearAll removes every draft and keeps other preferences', () async {
    SharedPreferences.setMockInitialValues({'other': 'keep'});
    await store.write('GC1', draft());
    await store.write('GC2', draft());

    await store.clearAll();

    expect(await store.read('GC1'), isNull);
    expect(await store.read('GC2'), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('other'), 'keep');
  });

  test('an unknown trackable action is dropped', () async {
    SharedPreferences.setMockInitialValues({
      'logDraft.GC1': jsonEncode({
        'date': DateTime(2026, 1, 1).toIso8601String(),
        'markdown': '',
        'trackables': {'TB1': 'dance'},
      }),
    });

    final read = (await store.read('GC1'))!;

    expect(read.trackables, isEmpty);
  });
}
