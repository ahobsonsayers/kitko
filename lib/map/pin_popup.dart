import 'package:flutter/material.dart';

import '../api/cache.dart';

/// Bottom sheet with the bare M1 cache facts: name, type, distance.
/// Deliberately no premium flag — all pins look the same.
class PinPopup extends StatelessWidget {
  const PinPopup({
    super.key,
    required this.cache,
    required this.distanceMeters,
  });

  final Cache cache;
  final double distanceMeters;

  String get _distanceText {
    if (distanceMeters < 1000) return '${distanceMeters.round()} m';
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(cache.name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(cache.typeName),
            Text(_distanceText),
          ],
        ),
      ),
    );
  }
}
