import 'package:flutter/widgets.dart';

import '../log/log_date.dart';

/// True when the device writes the day first: the platform locale, not the
/// app's, whose `en` support resolves without a country.
bool get deviceDayFirst =>
    WidgetsBinding.instance.platformDispatcher.locale.countryCode != 'US';

/// A date in the device's own order, zero padded: 05/03/2026 or 03/05/2026.
String formatDate(DateTime date, {bool? dayFirst}) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return (dayFirst ?? deviceDayFirst)
      ? '$day/$month/${date.year}'
      : '$month/$day/${date.year}';
}

/// The date in the site's raw text, written in the device's own order.
///
/// The site prints the order its account setting asks for, so a slashed date is
/// read with [format] when known. Text that names no date is left as it is.
String formatSiteDate(String raw, {String? format}) {
  final dayFirst = deviceDayFirst;
  final date = parseLogVisited(raw, dayFirst: dayFirst, format: format);
  return date == null ? raw : formatDate(date, dayFirst: dayFirst);
}
