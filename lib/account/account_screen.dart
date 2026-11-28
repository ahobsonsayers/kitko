import 'package:flutter/material.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

import '../api/cache.dart';
import '../api/error_message.dart';
import '../api/geocaching_client.dart';
import '../map/map_reference.dart';
import '../widgets/error_card.dart';
import 'about_screen.dart';
import 'paged_cache_list.dart';

/// The three lists on the account tab.
enum AccountListKind { found, dnf, owned }

/// The signed-in user's avatar and their own cache lists.
class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.client,
    required this.mapReference,
    required this.onShowOnMap,
    required this.onSessionExpired,
    required this.onLogout,
  });

  final GeocachingClient client;
  final MapReference mapReference;
  final ValueChanged<Cache> onShowOnMap;
  final VoidCallback onSessionExpired;
  final VoidCallback onLogout;

  @override
  AccountScreenState createState() => AccountScreenState();
}

class AccountScreenState extends State<AccountScreen> {
  UserProfile? _profile;
  String? _profileError;
  bool _profileLoading = true;

  AccountListKind? _open;
  final _visited = <AccountListKind>{};

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _profileLoading = true;
      _profileError = null;
    });
    try {
      final profile = await widget.client.profile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _profileLoading = false;
      });
    } on SessionExpiredException {
      if (!mounted) return;
      setState(() => _profileLoading = false);
      widget.onSessionExpired();
    } on Object catch (error) {
      _profileFailed(
        requestErrorMessage(
          error,
          fallback: 'Could not load your profile — try again',
        ),
      );
    }
  }

  void _profileFailed(String message) {
    if (!mounted) return;
    setState(() {
      _profileError = message;
      _profileLoading = false;
    });
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'The stored geocaching.com session will be removed from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed == true) widget.onLogout();
  }

  /// Returns to the hub. False when the hub is already showing.
  bool closeList() {
    if (_open == null) return false;
    setState(() => _open = null);
    return true;
  }

  Future<SearchPage> Function(int skip) _fetcher(
    AccountListKind kind,
    String username,
  ) => switch (kind) {
    AccountListKind.found => (skip) => widget.client.foundCaches(
      username: username,
      skip: skip,
      includeLogDates: true,
    ),
    AccountListKind.dnf => (skip) => widget.client.dnfCaches(skip: skip),
    AccountListKind.owned => (skip) => widget.client.ownedCaches(
      username: username,
      skip: skip,
    ),
  };

  String _emptyText(AccountListKind kind) => switch (kind) {
    AccountListKind.found => 'No finds yet',
    AccountListKind.dnf => 'No Did Not Find (DNF) logs',
    AccountListKind.owned => 'No caches hidden',
  };

  String _label(AccountListKind kind) => switch (kind) {
    AccountListKind.found => 'Found',
    AccountListKind.dnf => 'Did Not Find (DNF)',
    AccountListKind.owned => 'Owned',
  };

  @override
  Widget build(BuildContext context) {
    final open = _open;
    return Scaffold(
      appBar: AppBar(
        title: Text(open == null ? 'Account' : _label(open)),
        leading: open == null ? null : BackButton(onPressed: () => closeList()),
        actions: [
          if (open == null)
            IconButton(
              tooltip: 'Log out',
              onPressed: _confirmLogout,
              icon: const Icon(Icons.logout),
            ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_profileLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_profileError != null) {
      return ErrorCard(message: _profileError!, onRetry: _loadProfile);
    }
    final profile = _profile;
    if (profile == null) {
      return const Center(child: Text('Not signed in'));
    }
    final username = profile.username;
    final open = _open;
    return IndexedStack(
      index: open == null ? 0 : open.index + 1,
      children: [
        _hub(profile),
        for (final kind in AccountListKind.values)
          _visited.contains(kind)
              ? PagedCacheList(
                  key: ValueKey(kind),
                  fetch: _fetcher(kind, username),
                  emptyText: _emptyText(kind),
                  mapReference: widget.mapReference,
                  onShowOnMap: widget.onShowOnMap,
                  onSessionExpired: widget.onSessionExpired,
                  loadingText: kind == AccountListKind.dnf
                      ? 'Checking DNFs…'
                      : null,
                )
              : const SizedBox.shrink(),
      ],
    );
  }

  Widget _hub(UserProfile profile) {
    final theme = Theme.of(context);
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: theme.colorScheme.secondaryContainer,
                foregroundImage: profile.avatarUrl == null
                    ? null
                    : NetworkImage(profile.avatarUrl!),
                onForegroundImageError: profile.avatarUrl == null
                    ? null
                    : (_, _) {},
                child: Text(
                  _initial(profile.username),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  profile.username,
                  style: theme.textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        _sectionHeader('Your caches'),
        _hubRow(AccountListKind.found, PhosphorIconsFill.smiley),
        _hubRow(AccountListKind.dnf, PhosphorIconsFill.smileySad),
        _hubRow(AccountListKind.owned, PhosphorIconsFill.userList),
        _sectionHeader('About', top: 16),
        ListTile(
          leading: const Icon(PhosphorIconsFill.info),
          title: const Text('Credits & licences'),
          subtitle: const Text('Map data and open source licences'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showAbout(context),
        ),
      ],
    );
  }

  Widget _sectionHeader(String title, {double top = 8}) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, top, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _hubRow(AccountListKind kind, IconData icon) => ListTile(
    leading: Icon(icon),
    title: Text(_label(kind)),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => setState(() {
      _open = kind;
      _visited.add(kind);
    }),
  );

  String _initial(String? username) {
    final name = username?.trim() ?? '';
    if (name.isEmpty) return '?';
    return String.fromCharCode(name.runes.first).toUpperCase();
  }
}
