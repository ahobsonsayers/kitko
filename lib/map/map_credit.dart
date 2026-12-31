import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kitko/theme/app_theme.dart';
import 'package:kitko/widgets/compact_dialog.dart';
import 'package:kitko/widgets/external_link.dart';

final _openFreeMap = Uri.parse('https://openfreemap.org');
final _openMapTiles = Uri.parse('https://www.openmaptiles.org/');
final _copyright = Uri.parse('https://www.openstreetmap.org/copyright');
final _lightMapInk = appColorScheme(Brightness.light).onSurface;
final _darkMapInk = appColorScheme(Brightness.dark).onSurface;

/// The attribution behind the © button: the providers, and ways to their
/// licences.
Future<void> showMapCredit(BuildContext context) => showDialog<void>(
  context: context,
  builder: (dialogContext) => CompactDialog(
    title: const Text('Map data'),
    contentTextStyle: Theme.of(dialogContext).textTheme.bodyMedium,
    content: Wrap(
      spacing: 8,
      children: [
        _AttributionLine(label: 'Map tiles by OpenFreeMap', uri: _openFreeMap),
        _AttributionLine(label: '© OpenMapTiles', uri: _openMapTiles),
        _AttributionLine(
          label: '© OpenStreetMap contributors, under the ODbL',
          uri: _copyright,
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(dialogContext).pop(),
        child: const Text('Close'),
      ),
    ],
  ),
);

class _AttributionLine extends StatelessWidget {
  const _AttributionLine({required this.label, required this.uri});

  final String label;
  final Uri uri;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => unawaited(openExternalUrl(context, uri)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Align(
        widthFactor: 1,
        alignment: Alignment.centerLeft,
        child: Text(label),
      ),
    ),
  );
}

/// The map's collapsed attribution credit: an info button in the corner,
/// which the attribution guidelines accept while the licences are a tap away.
/// The ink follows [mapBrightness], not the app theme.
class MapCredit extends StatelessWidget {
  const MapCredit({
    super.key,
    required this.onTap,
    required this.mapBrightness,
  });

  final VoidCallback onTap;
  final Brightness mapBrightness;

  @override
  Widget build(BuildContext context) {
    final ink = mapBrightness == Brightness.light ? _lightMapInk : _darkMapInk;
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
              child: Icon(Icons.copyright, size: 20, color: ink),
            ),
          ),
        ),
      ),
    );
  }
}
