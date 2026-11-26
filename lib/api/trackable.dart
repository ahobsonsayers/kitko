/// A trackable (Travel Bug or Geocoin) resolved from its TB code.
class Trackable {
  const Trackable({
    required this.code,
    required this.name,
    this.typeName,
    this.owner,
    this.lastSeen,
  });

  final String code;
  final String name;
  final String? typeName;
  final String? owner;
  final String? lastSeen;
}

class TrackableLookupException implements Exception {
  TrackableLookupException(this.message);

  final String message;

  @override
  String toString() => message;
}

final _trackableCodePattern = RegExp(r'^TB[0-9A-HJKMNP-TV-Z]{1,6}$');

/// Whether [text] is shaped like a trackable code.
bool isTrackableCode(String text) =>
    _trackableCodePattern.hasMatch(text.trim().toUpperCase());
