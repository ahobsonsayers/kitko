import 'package:intl/intl.dart';

/// The day a logbook's raw visit text names.
///
/// The site prints the date in the account's own format, so [format] decides a
/// slashed or dotted date. Without it, a slashed date is read from [dayFirst]
/// unless a number above 12 decides it. A month word is read in either order.
/// An impossible date is null, and the log cannot be edited.
DateTime? parseLogVisited(
  String raw, {
  required bool dayFirst,
  String? format,
}) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  if (format != null) {
    final parsed = _parseFormat(text, format);
    if (parsed != null) return parsed;
  }

  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
  if (iso != null) {
    return _valid(int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!));
  }

  final slashed = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$')
      .firstMatch(text);
  if (slashed == null) return _wordDate(text);
  final first = int.parse(slashed[1]!);
  final second = int.parse(slashed[2]!);
  final year = int.parse(slashed[3]!);
  final firstIsDay = first > 12 || (second <= 12 && dayFirst);
  return firstIsDay ? _valid(year, second, first) : _valid(year, first, second);
}

DateTime? _parseFormat(String text, String format) {
  try {
    final date = DateFormat(format, 'en_US').parseStrict(text);
    return _valid(date.year, date.month, date.day);
  } on FormatException {
    return null;
  }
}

/// "5 Mar 2026" and "Mar 5, 2026", the two shapes the site's date text takes.
DateTime? _wordDate(String text) {
  final dayFirst = RegExp(r'^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})$');
  final monthFirst = RegExp(r'^([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})$');
  final asDayFirst = dayFirst.firstMatch(text);
  if (asDayFirst != null) {
    final month = _monthOf(asDayFirst[2]!);
    return month == null
        ? null
        : _valid(int.parse(asDayFirst[3]!), month, int.parse(asDayFirst[1]!));
  }
  final asMonthFirst = monthFirst.firstMatch(text);
  if (asMonthFirst == null) return null;
  final month = _monthOf(asMonthFirst[1]!);
  return month == null
      ? null
      : _valid(int.parse(asMonthFirst[3]!), month, int.parse(asMonthFirst[2]!));
}

const _monthNames = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

int? _monthOf(String name) {
  if (name.length < 3) return null;
  final month = _monthNames.indexOf(name.substring(0, 3).toLowerCase()) + 1;
  return month == 0 ? null : month;
}

DateTime? _valid(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  if (date.month != month || date.day != day) return null;
  return date;
}
