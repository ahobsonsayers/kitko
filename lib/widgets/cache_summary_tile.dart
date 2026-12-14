import 'package:flutter/material.dart';

import '../api/cache.dart';
import '../format/date.dart';
import '../format/distance.dart';
import '../map/cache_pin.dart';

/// One cache row in the search or account lists.
///
/// Shows the same facts as the collapsed map card: type glyph, name, type and
/// code, plus the distance when the user's position is known. The glyph can
/// carry the user's logged-status face.
class CacheSummaryTile extends StatelessWidget {
  const CacheSummaryTile({
    super.key,
    required this.cache,
    required this.onTap,
    this.distanceMeters,
    this.logDate,
    this.showStatus = false,
  });

  final Cache cache;
  final VoidCallback? onTap;
  final double? distanceMeters;

  /// The raw log date from My Logs, shown in the device's own date order.
  final String? logDate;

  /// Whether the leading glyph carries the logged-status face. Off in account
  /// lists: every row there has the same status.
  final bool showStatus;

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
    final facts = Text(
      '${cache.typeName} · ${cache.geocode}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    Widget subtitle;
    var threeLine = false;
    if (date == null || date.isEmpty) {
      subtitle = facts;
    } else {
      threeLine = true;
      subtitle = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          facts,
          Text(
            'Logged ${formatSiteDate(date)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }
    return ListTile(
      onTap: onTap,
      isThreeLine: threeLine,
      leading: glyph,
      title: Text(cache.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: subtitle,
      trailing: distance == null ? null : Text(formatDistance(distance)),
    );
  }
}
