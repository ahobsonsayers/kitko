import 'package:flutter/material.dart';
import 'package:kitko/log/log_type.dart';
import 'package:kitko/theme/motion.dart';
import 'package:kitko/widgets/cache_visuals.dart';

/// The site's log types as a touch-first grid: two columns, one at large text.
class LogTypeGrid extends StatelessWidget {
  const LogTypeGrid({
    super.key,
    required this.types,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  final List<LogType> types;
  final int? selected;
  final ValueChanged<int> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final oneColumn = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = oneColumn
            ? constraints.maxWidth
            : (constraints.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final type in types)
              SizedBox(
                width: width,
                child: _TypeTile(
                  type: type,
                  selected: type.id == selected,
                  onTap: enabled ? () => onSelected(type.id) : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The face colours are tuned for a light tile; on the dark container the
/// trail green falls to 2.4:1, so it is lifted toward white there.
Color _onTile(Color face, ThemeData theme) =>
    theme.brightness == Brightness.dark
    ? Color.alphaBlend(Colors.white.withValues(alpha: 0.4), face)
    : face;

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final LogType type;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final iconColor = switch (type.id) {
      2 => _onTile(foundFaceColor, theme),
      3 => _onTile(dnfFaceColor, theme),
      _ => theme.colorScheme.onSurfaceVariant,
    };
    final duration = AppMotion.durationOf(context, AppMotion.quick);
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? '${type.label}, selected' : type.label,
      child: AnimatedContainer(
        key: ValueKey('log-type-tile-${type.id}'),
        duration: duration,
        curve: AppMotion.ease,
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    if (!selected) AppMotion.selectionHaptic();
                    onTap!();
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(type.icon, size: 20, color: iconColor),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        type.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 24,
                      height: 18,
                      child: AnimatedScale(
                        scale: selected ? 1 : 0,
                        duration: duration,
                        curve: AppMotion.spring,
                        child: Icon(
                          Icons.check_circle,
                          key: ValueKey('log-type-check-${type.id}'),
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
