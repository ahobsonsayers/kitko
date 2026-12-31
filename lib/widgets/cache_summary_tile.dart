import 'package:flutter/material.dart';
import 'package:kitko/widgets/cache_visuals.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

import '../api/cache.dart';
import '../format/date.dart';
import '../format/distance.dart';

/// One cache row in the search or account lists.
///
/// Shows the same facts as the collapsed map card: type glyph, name, type and
/// code, plus the distance when the user's position is known or the map List
/// has an estimate. An estimated distance carries a leading `~`. The glyph can
/// carry the user's logged-status face.
class CacheSummaryTile extends StatelessWidget {
  const CacheSummaryTile({
    super.key,
    required this.cache,
    required this.onTap,
    this.distanceMeters,
    this.logDate,
    this.showStatus = false,
    this.isPremium,
    this.estimatedDistance = false,
    this.dateFormat,
  });

  final Cache cache;
  final VoidCallback? onTap;
  final double? distanceMeters;

  /// The raw log date from My Logs, shown in the device's own date order.
  final String? logDate;

  /// How the site account writes dates, so the raw date is read correctly.
  final String? dateFormat;

  /// Whether the account is Premium. Null until the profile read lands, and
  /// unknown in lists that never read it; only a Basic account is told the
  /// cache is Premium only.
  final bool? isPremium;

  /// Whether the leading glyph carries the logged-status face. Off in account
  /// lists: every row there has the same status.
  final bool showStatus;

  /// Whether [distanceMeters] is an estimate, shown with a leading `~`.
  final bool estimatedDistance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = pinStyleFor(cache.typeId);
    final distance = distanceMeters;
    final date = logDate;
    Widget glyph = CacheGlyph(style: style, size: 24, color: style.color);
    if (showStatus && (cache.userFound || cache.userDidNotFind)) {
      glyph = Stack(
        clipBehavior: Clip.none,
        children: [
          glyph,
          Positioned(
            right: -2,
            top: -2,
            child: StatusFace(
              found: cache.userFound,
              glyphSize: 24,
              semanticLabel: cache.userFound ? 'Found' : 'Did not find',
            ),
          ),
        ],
      );
    }
    final facts = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${cache.typeName} · ${cache.geocode}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (cache.premiumOnly)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Container(
              key: const ValueKey('premium-mark'),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 2),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isPremium == false
                        ? PhosphorIconsFill.lock
                        : PhosphorIconsFill.crown,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isPremium == false ? 'Premium only' : 'Premium',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    final logLine = date == null || date.isEmpty
        ? null
        : Text(
            'Logged ${formatSiteDate(date, format: dateFormat)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
    final subtitle = logLine == null
        ? facts
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [facts, logLine],
          );
    final threeLine = cache.premiumOnly || logLine != null;
    return ListTile(
      onTap: onTap,
      isThreeLine: threeLine,
      leading: glyph,
      title: Text(cache.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: subtitle,
      trailing: distance == null
          ? null
          : Text(
              estimatedDistance
                  ? '~${formatDistance(distance)}'
                  : formatDistance(distance),
            ),
    );
  }
}
