import 'package:flutter/material.dart';

import '../api/cache.dart';
import '../format/distance.dart';
import '../map/cache_pin.dart';

/// One cache row in the search or account lists.
///
/// Shows the same facts as the collapsed map card: type glyph, name, type and
/// code, plus the distance when the user's position is known.
class CacheSummaryTile extends StatelessWidget {
  const CacheSummaryTile({
    super.key,
    required this.cache,
    required this.onTap,
    this.distanceMeters,
  });

  final Cache cache;
  final VoidCallback onTap;
  final double? distanceMeters;

  @override
  Widget build(BuildContext context) {
    final style = pinStyleFor(cache.typeId);
    final distance = distanceMeters;
    return ListTile(
      onTap: onTap,
      leading: CacheGlyph(style: style, size: 24, color: style.color),
      title: Text(cache.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${cache.typeName} · ${cache.geocode}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: distance == null ? null : Text(formatDistance(distance)),
    );
  }
}
