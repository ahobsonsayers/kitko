import '../api/coordinate_parser.dart';

/// Formats a coordinate pair the way geocaching pages show it.
String formatCoordinates(double lat, double lon) {
  final latDdm = toDdm(lat, latitude: true);
  final lonDdm = toDdm(lon, latitude: false);
  final latDegrees = latDdm.degrees.toString().padLeft(2, '0');
  final lonDegrees = lonDdm.degrees.toString().padLeft(3, '0');
  final latMinutes = latDdm.minutes.toStringAsFixed(3);
  final lonMinutes = lonDdm.minutes.toStringAsFixed(3);
  return '${latDdm.hemisphere} $latDegrees° $latMinutes '
      '${lonDdm.hemisphere} $lonDegrees° $lonMinutes';
}

/// A `geo:` link that lets Android pick among the installed map apps.
///
/// The label is encoded by hand because `queryParameters` turns spaces into
/// `+`, which some map apps show literally.
Uri coordinatesLink(double lat, double lon, String label, {int decimals = 5}) {
  final point =
      '${lat.toStringAsFixed(decimals)},${lon.toStringAsFixed(decimals)}';
  return Uri.parse('geo:$point?q=$point(${_encodeLabel(label)})');
}

/// Parentheses are legal in a query but would close the label early.
String _encodeLabel(String label) =>
    Uri.encodeComponent(label).replaceAll('(', '%28').replaceAll(')', '%29');
