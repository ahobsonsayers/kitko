import 'package:flutter/material.dart';

import 'licences_screen.dart';

/// Pushes the settings page.
void showSettings(
  BuildContext context, {
  required VoidCallback onLogout,
  required ThemeMode themeMode,
  required ValueChanged<ThemeMode> onThemeModeChanged,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => SettingsScreen(
      onLogout: onLogout,
      themeMode: themeMode,
      onThemeModeChanged: onThemeModeChanged,
    ),
  ),
);

/// Log out, and the app's attribution and licences.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.onLogout,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final VoidCallback onLogout;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // The route captures the mode from the tap that opened it, so the page keeps
  // its own selection; the app's rebuild never reaches this widget's fields.
  late ThemeMode _mode = widget.themeMode;

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeMode != widget.themeMode) _mode = widget.themeMode;
  }

  void _pickTheme(ThemeMode mode) {
    setState(() => _mode = mode);
    widget.onThemeModeChanged(mode);
  }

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
    widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          _sectionHeader(context, 'Account'),
          ListTile(
            iconColor: theme.colorScheme.error,
            textColor: theme.colorScheme.error,
            leading: const Icon(Icons.logout),
            title: const Text('Log out'),
            onTap: () => _confirmLogout(context),
          ),
          const Divider(height: 1),
          _sectionHeader(context, 'Appearance'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Theme', style: theme.textTheme.bodyLarge),
                const SizedBox(height: 8),
                SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('System'),
                    ),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (selection) =>
                      _pickTheme(selection.first),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          _sectionHeader(context, 'App'),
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

  Widget _sectionHeader(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
