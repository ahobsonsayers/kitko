/// Parses the coordinate display used on geocaching.com cache pages.
///
/// Accepts `N 39° 51.180 W 081° 36.270` (degrees and decimal minutes) and
/// `39.853, -81.6045` (decimal degrees).
({double lat, double lon}) parseGcCoordinate(String text) {
  final normalized = text.replaceAll('\u00a0', ' ').trim();

  final ddm = _degreesMinutes.firstMatch(normalized);
  if (ddm != null) {
    return (
      lat: _toDegrees(ddm.group(1)!, ddm.group(2)!, ddm.group(3)!, 90),
      lon: _toDegrees(ddm.group(4)!, ddm.group(5)!, ddm.group(6)!, 180),
    );
  }

  final decimal = _decimalDegrees.firstMatch(normalized);
  if (decimal != null) {
    final lat = double.parse(decimal.group(1)!);
    final lon = double.parse(decimal.group(2)!);
    if (lat.abs() > 90 || lon.abs() > 180) {
      throw const FormatException('coordinate out of range');
    }
    return (lat: lat, lon: lon);
  }

  throw const FormatException('not a coordinate');
}

final _degreesMinutes = RegExp(
  r"([NS])\s*(\d{1,3})\s*[°º]\s*(\d+(?:\.\d+)?)\s*[′']?\s*"
  r"([EW])\s*(\d{1,3})\s*[°º]\s*(\d+(?:\.\d+)?)",
  caseSensitive: false,
);

final _decimalDegrees = RegExp(r'^(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)$');

double _toDegrees(
  String hemisphere,
  String degrees,
  String minutes,
  double limit,
) {
  final decimalMinutes = double.parse(minutes);
  if (decimalMinutes >= 60) {
    throw const FormatException('minutes out of range');
  }
  final value = int.parse(degrees) + decimalMinutes / 60;
  if (value > limit) throw const FormatException('coordinate out of range');
  return hemisphere.toUpperCase() == 'S' || hemisphere.toUpperCase() == 'W'
      ? -value
      : value;
}
