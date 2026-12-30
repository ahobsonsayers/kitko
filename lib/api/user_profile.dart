/// The signed-in user as the website reports them.
class UserProfile {
  const UserProfile({
    required this.username,
    this.avatarUrl,
    this.referenceCode,
    this.isPremium = false,
    this.dateFormat,
  });

  final String username;
  final String? avatarUrl;

  /// The site's public reference for this account, needed for its own APIs.
  final String? referenceCode;

  /// Premium or Charter: the two states that can give favourite points.
  final bool isPremium;

  /// How the account writes dates on the site, e.g. `MM/dd/yyyy`.
  final String? dateFormat;
}
