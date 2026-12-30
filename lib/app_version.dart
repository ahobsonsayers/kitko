const _buildName = String.fromEnvironment('FLUTTER_BUILD_NAME');

/// Used when a build carries no version name, such as a bare development run.
const fallbackClientVersion = 'develop';

/// The client token the site receives, for example `kitko/1.2.3`.
String clientUserAgentFor(String version) {
  final trimmed = version.trim();
  return 'kitko/${trimmed.isEmpty ? fallbackClientVersion : trimmed}';
}

/// The client token for the version name Flutter passes at build time.
String get clientUserAgent => clientUserAgentFor(_buildName);
