import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

final _copyright = Uri.parse('https://www.openstreetmap.org/copyright');

/// The attribution behind the © button: the notice, and a way to its licence.
Future<void> showMapCredit(BuildContext context) => showDialog<void>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    title: const Text('Map data'),
    content: InkWell(
      onTap: () => launchUrl(_copyright, mode: LaunchMode.externalApplication),
      child: const Text('© OpenStreetMap contributors, under the ODbL'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(dialogContext).pop(),
        child: const Text('Close'),
      ),
    ],
  ),
);

/// The map's collapsed OpenStreetMap credit: an info button in the corner,
/// which the attribution guidelines accept while the licence is a tap away.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: 'Map data credits',
      container: true,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            key: const ValueKey('map-credit'),
            dimension: 48,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Icon(
                Icons.copyright,
                size: 20,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
