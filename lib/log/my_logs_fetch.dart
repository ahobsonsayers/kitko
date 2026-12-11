import 'package:geocache/api/cache_details.dart';
import 'package:geocache/api/cache_logger.dart';

/// My own logs on [details]'s cache, every page, newest first.
///
/// The site's own-log filter keeps this small, so the loop stops on the first
/// short page instead of counting anything.
Future<List<CacheLog>> allMyLogs(
  CacheLogger logger,
  CacheDetails details,
) async {
  final logs = <CacheLog>[];
  for (var page = 1; ; page++) {
    final batch = await logger.fetchMyLogs(details, logPage: page);
    logs.addAll(batch.where((log) => log.code.isNotEmpty));
    if (batch.length < 25) break;
  }
  return logs;
}
