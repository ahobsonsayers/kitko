import 'package:flutter/material.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

/// The map's "centre on me" button: raised, round, 48 dp like the compass.
class LocateButton extends StatelessWidget {
  const LocateButton({super.key, required this.onPressed, this.busy = false});

  final VoidCallback onPressed;

  /// A fix is in flight: spin, and take no taps.
  final bool busy;

  static const _size = 48.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onTap = busy ? null : onPressed;
    return Tooltip(
      message: 'Centre on my location',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Centre on my location',
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: theme.colorScheme.surface,
          elevation: 3,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('map-locate'),
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(
              dimension: _size,
              child: Center(
                child: busy
                    ? const SizedBox.square(
                        key: ValueKey('locate-busy'),
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        PhosphorIconsFill.crosshair,
                        size: 24,
                        color: theme.colorScheme.onSurface,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
