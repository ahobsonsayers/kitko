import 'package:flutter_test/flutter_test.dart';
import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_logger.dart';
import 'package:kitko/log/my_logs_fetch.dart';

void main() {
  const details = CacheDetails(geocode: 'GC1');

  CacheLog log(String code) => CacheLog(
    type: 'Found it',
    author: 'a',
    date: 'today',
    text: '',
    code: code,
  );

  test('combines pages in order', () async {
    final logger = _FakeCacheLogger(
      (page) async => switch (page) {
        1 => [for (var i = 1; i <= 25; i++) log('GL$i')],
        2 => [log('GL26'), log('GL27')],
        _ => throw StateError('extra page requested'),
      },
    );

    final logs = await allMyLogs(logger, details);

    expect(logs.map((log) => log.code), [for (var i = 1; i <= 27; i++) 'GL$i']);
    expect(logger.calls, 2);
  });

  test('stops when a full repeated page adds no new log code', () async {
    final page = List.generate(25, (i) => log('GL${i + 1}'));
    final logger = _FakeCacheLogger((pageNumber) async {
      if (pageNumber <= 2) return page;
      throw StateError('extra page requested');
    });

    final logs = await allMyLogs(logger, details);

    expect(logs, hasLength(25));
    expect(logger.calls, 2);
  });

  test('stops at the page cap with fresh full pages', () async {
    final logger = _FakeCacheLogger((page) async {
      if (page > 40) throw StateError('extra page requested');
      return List.generate(25, (i) => log('GL${page}_$i'));
    });

    final logs = await allMyLogs(logger, details);

    expect(logger.calls, 40);
    expect(logs, hasLength(1000));
  });

  test('skips logs with empty codes', () async {
    final logger = _FakeCacheLogger((_) async => [log(''), log('GL1')]);

    final logs = await allMyLogs(logger, details);

    expect(logs.map((log) => log.code), ['GL1']);
  });

  test('returns duplicate codes across pages once', () async {
    final firstPage = List.generate(25, (i) => log('GL${i + 1}'));
    final logger = _FakeCacheLogger(
      (page) async => switch (page) {
        1 => firstPage,
        2 => [log('GL25'), log('GL26')],
        _ => throw StateError('extra page requested'),
      },
    );

    final logs = await allMyLogs(logger, details);

    expect(logs.map((log) => log.code), [for (var i = 1; i <= 26; i++) 'GL$i']);
    expect(logger.calls, 2);
  });
}

class _FakeCacheLogger implements CacheLogger {
  _FakeCacheLogger(this._fetch);

  final Future<List<CacheLog>> Function(int page) _fetch;
  int calls = 0;

  @override
  Future<List<CacheLog>> fetchMyLogs(CacheDetails details, {int logPage = 1}) {
    calls++;
    return _fetch(logPage);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
