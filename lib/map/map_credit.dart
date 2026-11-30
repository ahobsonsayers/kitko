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

  static const double _height = 30;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: 'Map data credits',
      container: true,
      excludeSemantics: true,
      // The drawn pill is 30 dp; the touch target is 48 dp tall.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: const StadiumBorder(),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  key: const ValueKey('map-credit'),
                  color: theme.colorScheme.surface,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(_height / 2),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    height: _height,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Text(
                          '© OSM',
                          style: theme.textTheme.labelMedium,
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
