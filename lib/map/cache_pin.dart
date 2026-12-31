import 'package:flutter/material.dart';
import 'package:kitko/widgets/cache_visuals.dart';

export 'package:kitko/widgets/cache_visuals.dart';

/// A round count bubble for a group of caches, coloured by its dominant type.
class ClusterPin extends StatelessWidget {
  const ClusterPin({super.key, required this.count, required this.typeId});

  /// The tap target, a little wider than a cache pin's shape.
  static const size = 40.0;

  final int count;
  final int? typeId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        shape: BoxShape.circle,
        border: Border.all(color: pinStyleFor(typeId).color, width: 3),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
      ),
      child: FittedBox(
        child: Text(
          '$count',
          style: TextStyle(
            color: theme.colorScheme.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

/// A teardrop pin coloured by cache type.
///
/// The tail's white edge ends at the bottom-centre of the box, so a marker
/// aligned [Alignment.topCenter] points exactly at the cache's coordinate.
class CachePin extends StatelessWidget {
  const CachePin({
    super.key,
    required this.typeId,
    this.selected = false,
    this.userFound = false,
    this.userDidNotFind = false,
    this.premiumOnly = false,
  });

  /// The transparent box the shape sits in: the tap target.
  static const tapSize = 48.0;

  /// The ring that marks the open cache's pin.
  static const selectedOutline = Color(0xFFE53935);

  final int? typeId;
  final bool selected;
  final bool userFound;
  final bool userDidNotFind;
  final bool premiumOnly;

  @override
  Widget build(BuildContext context) {
    final style = pinStyleFor(typeId);
    final glyphSize = cachePinCircleSize * 0.52;
    final showStatus = userFound || userDidNotFind;
    return SizedBox(
      width: cachePinWidth,
      height: cachePinHeight,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PinPainter(color: style.color, selected: selected),
            ),
          ),
          Positioned(
            left: (cachePinWidth - glyphSize) / 2,
            top: (cachePinCircleSize - glyphSize) / 2,
            child: CacheGlyph(style: style, size: glyphSize),
          ),
          if (showStatus)
            Positioned(
              right: 0,
              top: 0,
              child: ExcludeSemantics(
                child: StatusFace(
                  found: userFound,
                  glyphSize: cachePinCircleSize,
                ),
              ),
            )
          else if (premiumOnly)
            Positioned(
              right: 0,
              top: 0,
              child: ExcludeSemantics(
                child: PremiumMark(glyphSize: cachePinCircleSize),
              ),
            ),
        ],
      ),
    );
  }
}

class _PinPainter extends CustomPainter {
  const _PinPainter({required this.color, required this.selected});

  final Color color;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(cachePinShape, Paint()..color = color);
    canvas.drawPath(
      cachePinShape,
      cachePinStroke(
        selected ? CachePin.selectedOutline : Colors.white,
        selected ? 4 : cachePinEdge,
      ),
    );
    if (selected) {
      canvas.drawPath(cachePinShape, cachePinStroke(Colors.white, 1.5));
    }
  }

  @override
  bool shouldRepaint(_PinPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.selected != selected;
}
