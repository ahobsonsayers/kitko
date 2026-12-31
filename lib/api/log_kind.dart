/// What a log says about the cache, shared by API caches and UI faces.
enum LogKind { found, dnf, note, maintenance, other }

/// Log type ids the site counts as finds: Found it, Attended, Webcam.
const findLogTypeIds = {2, 10, 11};

bool isFindLogType(int id) => findLogTypeIds.contains(id);
