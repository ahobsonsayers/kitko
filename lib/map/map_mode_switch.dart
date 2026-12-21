import 'package:flutter/material.dart';

/// The map screen's Map / List switch.
///
/// A 30 dp pill sits inside 48 dp touch targets. Selection is tonal, never the
/// map's Trail Primary accent.
class MapModeSwitch extends StatelessWidget {
  const MapModeSwitch({super.key, required this.list, required this.onChanged});

  final bool list;
  final ValueChanged<bool> onChanged;

  static const _segmentWidth = 64.0;
  static const _pillHeight = 30.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('map-list-switch'),
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Material(
            key: const ValueKey('map-mode-pill'),
            elevation: 3,
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(999),
            child: const SizedBox(
              width: _segmentWidth * 2,
              height: _pillHeight,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Segment(
                key: const ValueKey('map-view-button'),
                label: 'Map',
                selected: !list,
                onTap: () => onChanged(false),
              ),
              _Segment(
                key: const ValueKey('list-view-button'),
                label: 'List',
                selected: list,
                onTap: () => onChanged(true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      child: SizedBox(
        width: MapModeSwitch._segmentWidth,
        height: 48,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: const StadiumBorder(),
            child: Center(
              child: ExcludeSemantics(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: MapModeSwitch._pillHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.surfaceContainerHighest
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: selected
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant,
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
