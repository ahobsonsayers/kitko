import 'package:flutter/material.dart';
import 'package:kitko/theme/motion.dart';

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
    final duration = AppMotion.durationOf(context, AppMotion.quick);
    final targetColour = active
        ? theme.colorScheme.surfaceContainerHighest
        : theme.colorScheme.surface;
    final visual = TweenAnimationBuilder<Color?>(
      key: const ValueKey('map-filter-colour'),
      tween: ColorTween(begin: targetColour, end: targetColour),
      duration: duration,
      curve: AppMotion.ease,
      builder: (context, color, child) {
        final surface = Material(
          key: const ValueKey('map-filter-surface'),
          color: color,
          elevation: 3,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: child,
        );
        if (!active) return surface;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            surface,
            Positioned(
              top: -4,
              right: -4,
              child: TweenAnimationBuilder<double>(
                key: ValueKey(activeCount),
                tween: Tween(
                  begin: AppMotion.reduced(context) ? 1.0 : 0.6,
                  end: 1.0,
                ),
                duration: duration,
                curve: AppMotion.spring,
                builder: (context, t, child) => Transform.scale(
                  key: const ValueKey('map-filter-badge'),
                  scale: t,
                  child: child,
                ),
                child: Badge(
                  label: Text('$activeCount'),
                  backgroundColor: theme.colorScheme.inverseSurface,
                  textColor: theme.colorScheme.onInverseSurface,
                ),
              ),
            ),
          ],
        );
      },
      child: const SizedBox.square(
        dimension: _visualSize,
        child: Center(child: Icon(Icons.filter_alt_outlined, size: 20)),
      ),
    );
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
              customBorder: const _FilterInkBorder(),
              onTap: onPressed,
              child: Center(child: visual),
            ),
          ),
        ),
      ),
    );
  }
}

/// The tap ink matches the 40 dp surface inside the 48 dp touch target.
class _FilterInkBorder extends CircleBorder {
  const _FilterInkBorder();

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      super.getOuterPath(rect.deflate(4), textDirection: textDirection);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);
}
