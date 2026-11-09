import 'package:flutter/material.dart';

/// The colour and glyph a cache type is drawn with.
@immutable
class CachePinStyle {
  const CachePinStyle({required this.color, required this.icon});

  final Color color;
  final IconData icon;
}

// Every fill is dark enough for the white glyph to keep 3:1 contrast.
const _green = Color(0xFF388E3C);
const _orange = Color(0xFFE65100);
const _blue = Color(0xFF303F9F);
const _red = Color(0xFFD32F2F);
const _lightBlue = Color(0xFF0288D1);
const _purple = Color(0xFF7B1FA2);
const _olive = Color(0xFF827717);
const _grey = Color(0xFF616161);

/// The cache-type ids are the site's waypoint types.
const _styles = <int, CachePinStyle>{
  2: CachePinStyle(color: _green, icon: Icons.inventory_2),
  3: CachePinStyle(color: _orange, icon: Icons.route),
  4: CachePinStyle(color: _lightBlue, icon: Icons.visibility),
  5: CachePinStyle(color: _blue, icon: Icons.mail),
  6: CachePinStyle(color: _red, icon: Icons.event),
  8: CachePinStyle(color: _blue, icon: Icons.question_mark),
  9: CachePinStyle(color: _olive, icon: Icons.pets),
  11: CachePinStyle(color: _lightBlue, icon: Icons.photo_camera),
  12: CachePinStyle(color: _grey, icon: Icons.travel_explore),
  13: CachePinStyle(color: _red, icon: Icons.delete_sweep),
  137: CachePinStyle(color: _lightBlue, icon: Icons.public),
  453: CachePinStyle(color: _red, icon: Icons.celebration),
  1304: CachePinStyle(color: _olive, icon: Icons.explore),
  1306: CachePinStyle(color: _purple, icon: Icons.science),
  1853: CachePinStyle(color: _purple, icon: Icons.science),
  1858: CachePinStyle(color: _blue, icon: Icons.sports_esports),
  7005: CachePinStyle(color: _red, icon: Icons.stadium),
};

const _unknownStyle = CachePinStyle(color: _grey, icon: Icons.help_outline);

CachePinStyle pinStyleFor(int? typeId) => _styles[typeId] ?? _unknownStyle;

/// The type a cluster of caches is coloured by: the most common one, ties
/// keeping the type that appears first (the API's nearest-first order).
int? dominantTypeId(Iterable<int?> typeIds) {
  final counts = <int, int>{};
  for (final id in typeIds) {
    if (id != null) counts[id] = (counts[id] ?? 0) + 1;
  }
  int? dominant;
  var best = 0;
  for (final entry in counts.entries) {
    if (entry.value > best) {
      best = entry.value;
      dominant = entry.key;
    }
  }
  return dominant;
}

/// A round count bubble for a group of caches, coloured by its dominant type.
class ClusterPin extends StatelessWidget {
  const ClusterPin({super.key, required this.count, required this.typeId});

  /// The tap target, a little wider than a cache pin's shape.
  static const size = 40.0;

  final int count;
  final int? typeId;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: pinStyleFor(typeId).color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)],
      ),
      child: FittedBox(
        child: Text(
          '$count',
          style: const TextStyle(
            color: Colors.white,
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
/// The tail tip is the bottom-centre of the box, so a marker aligned
/// [Alignment.topCenter] points exactly at the cache's coordinate.
class CachePin extends StatelessWidget {
  const CachePin({super.key, required this.typeId, this.selected = false});

  static const _tailHeight = 6.0;

  /// The visible shape; smaller than the tap box.
  static const size = 34.0;

  /// The transparent box the shape sits in: the tap target.
  static const tapSize = 48.0;

  /// The ring that marks the open cache's pin.
  static const selectedOutline = Color(0xFFE53935);

  final int? typeId;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final style = pinStyleFor(typeId);
    final body = size - _tailHeight;
    final glyphSize = body * 0.52;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PinPainter(color: style.color, selected: selected),
            ),
          ),
          Positioned(
            left: (size - glyphSize) / 2,
            top: (body - glyphSize) / 2,
            child: Icon(style.icon, size: glyphSize, color: Colors.white),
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
    final box = size.width;
    final body = box - CachePin._tailHeight;
    final circle = Path()
      ..addOval(
        Rect.fromCircle(center: Offset(box / 2, body / 2), radius: body / 2),
      );
    // The triangle starts under the circle so the two fills meet without a
    // seam; the circle is drawn over it.
    final tail = Path()
      ..moveTo(box / 2 - body * 0.20, body * 0.70)
      ..lineTo(box / 2, box)
      ..lineTo(box / 2 + body * 0.20, body * 0.70)
      ..close();

    // One shadow for the silhouette: drawShadow is costly and every visible
    // pin repaints on a camera move.
    final shape = Path()
      ..addPath(circle, Offset.zero)
      ..addPath(tail, Offset.zero);
    canvas.drawShadow(shape, Colors.black, 3, false);
    canvas.drawPath(tail, Paint()..color = color);
    canvas.drawPath(circle, Paint()..color = color);
    // The selected pin gets a red ring with a thin white seam, so it stands
    // out from any fill colour (including a red cache type).
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..color = selected ? CachePin.selectedOutline : Colors.white
      ..strokeWidth = selected ? 4 : 2;
    canvas.drawPath(circle, outline);
    if (selected) {
      canvas.drawPath(
        circle,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_PinPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.selected != selected;
}
