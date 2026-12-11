/// The day a logbook's raw visit text names.
///
/// The site prints the date in the account's own format, so a slashed date is
/// read day first or month first from [dayFirst] unless a number above 12
/// decides it. An impossible date is null, and the log cannot be edited.
DateTime? parseLogVisited(String raw, {required bool dayFirst}) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
  if (iso != null) {
    return _valid(int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!));
  }

  final slashed = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
  if (slashed == null) return null;
  final first = int.parse(slashed[1]!);
  final second = int.parse(slashed[2]!);
  final year = int.parse(slashed[3]!);
  final firstIsDay = first > 12 || (second <= 12 && dayFirst);
  return firstIsDay ? _valid(year, second, first) : _valid(year, first, second);
}

DateTime? _valid(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  if (date.month != month || date.day != day) return null;
  return date;
}
