import 'package:flutter/material.dart';

/// The map's collapsed OpenStreetMap credit: an info button in the corner,
/// which the attribution guidelines accept while the licence is a tap away.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key, required this.onTap});

  final VoidCallback onTap;

  static const double _size = 30;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: 'Map data credits',
      container: true,
      excludeSemantics: true,
      child: Material(
        key: const ValueKey('map-credit'),
        color: theme.colorScheme.surface,
        elevation: 3,
        borderRadius: BorderRadius.circular(_size / 2),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: _size,
            child: Center(child: Text('©', style: theme.textTheme.labelMedium)),
          ),
        ),
      ),
    );
  }
}
