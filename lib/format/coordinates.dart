/// Formats a decimal coordinate pair the way the card shows it.
String formatCoordinates(double lat, double lon, {int decimals = 5}) =>
    '${lat.toStringAsFixed(decimals)}, ${lon.toStringAsFixed(decimals)}';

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
