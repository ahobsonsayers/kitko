import 'package:flutter/material.dart';
import 'package:geocache/api/log_models.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

/// The trackables the user carries, each with the action it takes with this
/// log: do nothing, visit, or drop.
class LogTrackables extends StatelessWidget {
  const LogTrackables({
    super.key,
    required this.trackables,
    required this.actions,
    required this.onChanged,
    this.loading = false,
    this.error,
    this.onRetry,
  });

  final List<InventoryTrackable> trackables;
  final Map<String, TrackableActionKind> actions;
  final void Function(String referenceCode, TrackableActionKind kind) onChanged;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Text('Looking up your trackables…', style: quiet),
              ],
            ),
          ),
        if (error != null)
          Row(
            children: [
              Expanded(child: Text(error!, style: quiet)),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        for (final trackable in trackables)
          Padding(
            key: ValueKey('trackable-${trackable.referenceCode}'),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(
                  PhosphorIconsFill.tag,
                  size: 24,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trackable.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(trackable.referenceCode, style: quiet),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  label: 'Action for ${trackable.name}',
                  child: DropdownButton<TrackableActionKind>(
                    value:
                        actions[trackable.referenceCode] ??
                        TrackableActionKind.none,
                    underline: const SizedBox.shrink(),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: TrackableActionKind.none,
                        child: Text('Do nothing'),
                      ),
                      DropdownMenuItem(
                        value: TrackableActionKind.visit,
                        child: Text('Visit'),
                      ),
                      DropdownMenuItem(
                        value: TrackableActionKind.drop,
                        child: Text('Drop'),
                      ),
                    ],
                    onChanged: (kind) {
                      if (kind != null) {
                        onChanged(trackable.referenceCode, kind);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
