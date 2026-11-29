import 'package:flutter/material.dart';

import 'licences_screen.dart';

/// Pushes the settings page.
void showSettings(BuildContext context, {required VoidCallback onLogout}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(onLogout: onLogout),
      ),
    );

/// Log out, and the app's attribution and licences.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.onLogout});

  final VoidCallback onLogout;

  Future<void> _confirmLogout(BuildContext context) async {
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
    if (confirmed != true || !context.mounted) return;
    // Leave the stack first: logout swaps the app's home for the welcome
    // screen, and a live route would cover it.
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          ListTile(
            iconColor: theme.colorScheme.error,
            textColor: theme.colorScheme.error,
            leading: const Icon(Icons.logout),
            title: const Text('Log out'),
            onTap: () => _confirmLogout(context),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('Licences & copyright'),
            subtitle: const Text('Map data and open source licences'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicences(context),
          ),
        ],
      ),
    );
  }
}
