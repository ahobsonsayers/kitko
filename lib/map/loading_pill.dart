import 'package:flutter/material.dart';

/// The map's only loader: a small pill that spins while pins are on the way.
class LoadingPill extends StatelessWidget {
  const LoadingPill({super.key, this.compact = false});

  /// Shows only a spinner in an exact circle, for tight map corners.
  final bool compact;

  static const double _height = 30;
  static const double _spinner = 14;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const spinner = SizedBox.square(
      dimension: _spinner,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    return Semantics(
      label: 'Loading caches',
      liveRegion: true,
      container: true,
      excludeSemantics: true,
      child: Material(
        key: const ValueKey('loading-pill'),
        color: theme.colorScheme.surface,
        elevation: 3,
        borderRadius: BorderRadius.circular(_height / 2),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: _height,
          width: compact ? _height : null,
          child: compact
              ? const Center(child: spinner)
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      spinner,
                      const SizedBox(width: 8),
                      Text('Loading', style: theme.textTheme.labelMedium),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
