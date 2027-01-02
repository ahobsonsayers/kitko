/// Parses a latitude/longitude pair in common geocaching and map formats.
///
/// Accepts decimal degrees, degrees and decimal minutes, and degrees, minutes
/// and seconds. Degree, minute and second symbols are optional. Commas and
/// whitespace separate parts, and hemispheres may lead or trail each value.
({double lat, double lon})? tryParseCoordinate(String text) {
  final normalized = text
      .replaceAll('\u00a0', ' ')
      .replaceAll(_symbols, ' ')
      .replaceAll(_spacedDot, '.')
      .replaceAllMapped(_spacedSign, (match) => match[1]!);

  final tokens = <String>[];
  var last = 0;
  for (final match in _token.allMatches(normalized)) {
    if (normalized.substring(last, match.start).trim().isNotEmpty) return null;
    tokens.add(match.group(0)!);
    last = match.end;
  }
  if (normalized.substring(last).trim().isNotEmpty || tokens.isEmpty) {
    return null;
  }

  final direct = _parseTokens(tokens);
  if (direct != null) return direct;
  return _parseTokens(_mergeSplitDecimals(tokens));
}

final _integer = RegExp(r'^\d+$');

List<String> _mergeSplitDecimals(List<String> tokens) {
  final merged = <String>[];
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    if (!token.contains('.')) {
      merged.add(token);
      continue;
    }
    final buffer = StringBuffer(token);
    while (i + 1 < tokens.length && _integer.hasMatch(tokens[i + 1])) {
      buffer.write(tokens[i + 1]);
      i++;
    }
    merged.add(buffer.toString());
  }
  return merged;
}

({double lat, double lon})? _parseTokens(List<String> tokens) {
  final directions = <int>[];
  for (var i = 0; i < tokens.length; i++) {
    if (_isDirection(tokens[i])) directions.add(i);
  }
  if (directions.isEmpty) return _parseUnsignedPairs(tokens);
  if (directions.length != 2) return null;

  final firstDir = directions[0];
  final secondDir = directions[1];
  List<String>? latTokens;
  List<String>? lonTokens;

  if (firstDir == 0 && secondDir > 1 && secondDir < tokens.length - 1) {
    // D lat... D lon...
    latTokens = tokens.sublist(1, secondDir);
    lonTokens = tokens.sublist(secondDir + 1);
  } else if (firstDir > 0 &&
      secondDir == tokens.length - 1 &&
      secondDir > firstDir + 1) {
    // lat... D lon... D
    latTokens = tokens.sublist(0, firstDir);
    lonTokens = tokens.sublist(firstDir + 1, secondDir);
  } else if (firstDir == 0 &&
      secondDir == tokens.length - 1 &&
      (tokens.length - 2).isEven &&
      (tokens.length - 2) ~/ 2 <= 3) {
    // D lat... lon... D
    final middle = tokens.sublist(1, secondDir);
    final half = middle.length ~/ 2;
    latTokens = middle.sublist(0, half);
    lonTokens = middle.sublist(half);
  } else if (firstDir > 0 &&
      secondDir == firstDir + 1 &&
      secondDir < tokens.length - 1) {
    // lat... D D lon...
    latTokens = tokens.sublist(0, firstDir);
    lonTokens = tokens.sublist(secondDir + 1);
  } else {
    return null;
  }

  final firstHemisphere = tokens[firstDir].toUpperCase();
  final secondHemisphere = tokens[secondDir].toUpperCase();
  final firstIsLat = _isLatitude(firstHemisphere);
  if (firstIsLat == _isLatitude(secondHemisphere)) return null;

  final latitudeDir = firstIsLat ? firstHemisphere : secondHemisphere;
  final longitudeDir = firstIsLat ? secondHemisphere : firstHemisphere;
  final latitudeTokens = firstIsLat ? latTokens : lonTokens;
  final longitudeTokens = firstIsLat ? lonTokens : latTokens;

  final lat = _directionalComponent(latitudeTokens, latitudeDir, 90);
  final lon = _directionalComponent(longitudeTokens, longitudeDir, 180);
  if (lat == null || lon == null) return null;
  return (lat: lat, lon: lon);
}

/// Parses a coordinate the way cache pages show it.
({double lat, double lon}) parseGcCoordinate(String text) {
  final point = tryParseCoordinate(text);
  if (point == null) throw const FormatException('not a coordinate');
  return point;
}

/// Splits a decimal degree value into the pop-up's DDM fields.
({String hemisphere, int degrees, double minutes}) toDdm(
  double value, {
  required bool latitude,
}) {
  final negative = value.isNegative;
  final absolute = value.abs();
  var degrees = absolute.floor();
  var minutes = (absolute - degrees) * 60;
  minutes = (minutes * 1000).round() / 1000;
  if (minutes >= 60) {
    degrees += 1;
    minutes = 0;
  }
  final hemisphere = latitude ? (negative ? 'S' : 'N') : (negative ? 'W' : 'E');
  return (hemisphere: hemisphere, degrees: degrees, minutes: minutes);
}

final _symbols = RegExp(r'''[°º'′’"″,”;]''');
final _spacedDot = RegExp(r'\s*\.\s*');
final _spacedSign = RegExp(r'([+-])\s+(?=\d)');
final _token = RegExp(r'[NSEW]|[+-]?\d+(?:\.\d+)?', caseSensitive: false);

bool _isDirection(String token) =>
    token.length == 1 && 'NSEW'.contains(token.toUpperCase());

bool _isLatitude(String hemisphere) => hemisphere == 'N' || hemisphere == 'S';

({double value, bool negative})? _magnitude(
  List<String> numbers,
  double limit, {
  required bool allowNegative,
}) {
  if (numbers.isEmpty || numbers.length > 3) return null;
  if (allowNegative) {
    if (numbers.skip(1).any((n) => n.startsWith('-') || n.startsWith('+'))) {
      return null;
    }
  } else if (numbers.any((n) => n.startsWith('-'))) {
    return null;
  }

  var negative = false;
  if (numbers.length == 1) {
    final value = double.tryParse(numbers[0]);
    if (value == null || !value.isFinite) return null;
    negative = allowNegative && numbers[0].startsWith('-');
    final absolute = value.abs();
    if (absolute > limit) return null;
    return (value: absolute, negative: negative);
  }

  final degreeToken = numbers[0];
  final degrees = int.tryParse(degreeToken);
  if (degrees == null) return null;
  negative = allowNegative && degreeToken.startsWith('-');
  final degreeValue = degrees.abs().toDouble();
  if (degreeValue > limit) return null;

  if (numbers.length == 2) {
    final minutes = double.tryParse(numbers[1]);
    if (minutes == null || !minutes.isFinite || minutes < 0 || minutes >= 60) {
      return null;
    }
    final value = degreeValue + minutes / 60;
    if (value > limit) return null;
    return (value: value, negative: negative);
  }

  final minutes = int.tryParse(numbers[1]);
  if (minutes == null || minutes < 0 || minutes >= 60) return null;
  final seconds = int.tryParse(numbers[2]);
  if (seconds == null || seconds < 0 || seconds >= 60) return null;
  final value = degreeValue + minutes / 60 + seconds / 3600;
  if (value > limit) return null;
  return (value: value, negative: negative);
}

double? _directionalComponent(
  List<String> tokens,
  String hemisphere,
  double limit,
) {
  final magnitude = _magnitude(tokens, limit, allowNegative: false);
  if (magnitude == null) return null;
  return hemisphere == 'S' || hemisphere == 'W'
      ? -magnitude.value
      : magnitude.value;
}

({double lat, double lon})? _parseUnsignedPairs(List<String> tokens) {
  if (tokens.length == 2) {
    final lat = double.tryParse(tokens[0]);
    final lon = double.tryParse(tokens[1]);
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
      return null;
    }
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    return (lat: lat, lon: lon);
  }
  if (tokens.length == 4 || tokens.length == 6) {
    final half = tokens.length ~/ 2;
    final lat = _magnitude(tokens.sublist(0, half), 90, allowNegative: true);
    final lon = _magnitude(tokens.sublist(half), 180, allowNegative: true);
    if (lat == null || lon == null) return null;
    return (
      lat: lat.negative ? -lat.value : lat.value,
      lon: lon.negative ? -lon.value : lon.value,
    );
  }
  return null;
}
