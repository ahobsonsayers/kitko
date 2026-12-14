import 'package:flutter/material.dart';

/// The map's only loader: a small pill that spins while pins are on the way.
class LoadingPill extends StatelessWidget {
  const LoadingPill({
    super.key,
    this.label = 'Loading',
    this.semanticsLabel = 'Loading caches',
    this.pillKey = 'loading-pill',
  });

  final String? label;
  final String semanticsLabel;
  final String pillKey;

  static const double _height = 30;
  static const double _spinner = 14;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: semanticsLabel,
      liveRegion: true,
      container: true,
      excludeSemantics: true,
      child: Material(
        key: ValueKey(pillKey),
        color: theme.colorScheme.surface,
        elevation: 3,
        borderRadius: BorderRadius.circular(_height / 2),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: _height,
          child: Padding(
            // A lone spinner pads to the height, so the pill is a circle.
            padding: EdgeInsets.symmetric(
              horizontal: label == null ? (_height - _spinner) / 2 : 10,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox.square(
                  dimension: _spinner,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                if (label != null) ...[
                  const SizedBox(width: 8),
                  Text(label!, style: theme.textTheme.labelMedium),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
