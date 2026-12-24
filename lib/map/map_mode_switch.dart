import 'package:flutter/material.dart';

/// The map screen's Map / List switch.
///
/// A pill sits inside at least 48 dp touch targets. Selection is tonal, never
/// the map's Trail Primary accent.
class MapModeSwitch extends StatelessWidget {
  const MapModeSwitch({super.key, required this.list, required this.onChanged});

  final bool list;
  final ValueChanged<bool> onChanged;

  static const _segmentWidth = 64.0;
  static const _pillInset = 6.0;
  static const _pillPadding = 6.0;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      key: const ValueKey('map-list-switch'),
      constraints: const BoxConstraints(minHeight: 48),
      child: IntrinsicHeight(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              top: _pillInset,
              bottom: _pillInset,
              child: Material(
                key: const ValueKey('map-mode-pill'),
                elevation: 3,
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(999),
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
      ),
    );
  }
}

/// The tap ink matches the visible 36 dp pill inside the 48 dp touch target.
class _SegmentInkBorder extends StadiumBorder {
  const _SegmentInkBorder();

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final pill = Rect.fromLTRB(
      rect.left,
      rect.top + MapModeSwitch._pillInset,
      rect.right,
      rect.bottom - MapModeSwitch._pillInset,
    );
    return super.getOuterPath(pill, textDirection: textDirection);
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);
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
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: MapModeSwitch._segmentWidth,
          minHeight: 48,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: const _SegmentInkBorder(),
            child: ExcludeSemantics(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: const EdgeInsets.symmetric(
                  vertical: MapModeSwitch._pillInset,
                ),
                padding: const EdgeInsets.symmetric(
                  vertical: MapModeSwitch._pillPadding,
                ),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? scheme.surfaceContainerHighest
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  label,
                  style: theme.textTheme.titleMedium?.copyWith(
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
    );
  }
}
