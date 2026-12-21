import 'package:flutter/material.dart';

/// The map's filter button: a 40 dp visual inside a 48 dp touch target.
class MapFilterButton extends StatelessWidget {
  const MapFilterButton({
    super.key,
    required this.onPressed,
    this.activeCount = 0,
  });

  final VoidCallback onPressed;
  final int activeCount;

  static const _visualSize = 40.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = activeCount > 0;
    Widget surface = Material(
      key: const ValueKey('map-filter-surface'),
      color: active
          ? theme.colorScheme.surfaceContainerHighest
          : theme.colorScheme.surface,
      elevation: 3,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: const SizedBox.square(
        dimension: _visualSize,
        child: Center(child: Icon(Icons.filter_alt_outlined, size: 20)),
      ),
    );
    if (active) {
      surface = Badge(
        label: Text('$activeCount'),
        backgroundColor: theme.colorScheme.inverseSurface,
        textColor: theme.colorScheme.onInverseSurface,
        child: surface,
      );
    }
    return Tooltip(
      message: active ? 'Filter caches, $activeCount active' : 'Filter caches',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Filter caches',
        value: active ? '$activeCount active' : null,
        onTap: onPressed,
        excludeSemantics: true,
        child: SizedBox.square(
          dimension: 48,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('map-filter-button'),
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(child: surface),
            ),
          ),
        ),
      ),
    );
  }
}
