import 'package:flutter/material.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

/// The map's "centre on me" button: raised, round, 48 dp like the compass.
class LocateButton extends StatelessWidget {
  const LocateButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  static const _size = 48.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: 'Centre on my location',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Centre on my location',
        onTap: onPressed,
        excludeSemantics: true,
        child: Material(
          color: theme.colorScheme.primary,
          elevation: 3,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('map-locate'),
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox.square(
              dimension: _size,
              child: Center(
                child: Icon(
                  PhosphorIconsFill.crosshair,
                  size: 24,
                  color: theme.colorScheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
