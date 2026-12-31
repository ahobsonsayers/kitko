import 'package:kitko/api/cache_details.dart';
import 'package:kitko/api/cache_logger.dart';

// 1000 logs at 25 per page.
const maxPages = 40;

/// My own logs on [details]'s cache, newest first, deduplicated by log code.
///
/// Stops on a short page, when a page adds no new log, or after [maxPages]
/// pages.
Future<List<CacheLog>> allMyLogs(
  CacheLogger logger,
  CacheDetails details,
) async {
  final logs = <CacheLog>[];
  final seen = <String>{};
  for (var page = 1; page <= maxPages; page++) {
    final batch = await logger.fetchMyLogs(details, logPage: page);
    final before = logs.length;
    for (final log in batch) {
      if (log.code.isEmpty) continue;
      if (seen.add(log.code)) logs.add(log);
    }
    if (batch.length < 25 || logs.length == before) break;
  }
  return logs;
}
