import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

/// The colour and glyph a cache type is drawn with.
@immutable
class CachePinStyle {
  const CachePinStyle.icon({required this.color, required this.icon})
    : asset = null;

  const CachePinStyle.asset({required this.color, required this.asset})
    : icon = null;

  final Color color;
  final IconData? icon;
  final String? asset;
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
  2: CachePinStyle.icon(color: _green, icon: PhosphorIconsFill.cube),
  3: CachePinStyle.asset(color: _orange, asset: 'assets/icons/multi.svg'),
  4: CachePinStyle.icon(color: _lightBlue, icon: PhosphorIconsFill.ghost),
  5: CachePinStyle.icon(color: _blue, icon: PhosphorIconsFill.envelope),
  6: CachePinStyle.icon(color: _red, icon: PhosphorIconsFill.chatTeardrop),
  8: CachePinStyle.icon(color: _blue, icon: PhosphorIconsFill.question),
  9: CachePinStyle.icon(color: _olive, icon: PhosphorIconsFill.pawPrint),
  11: CachePinStyle.icon(color: _lightBlue, icon: PhosphorIconsFill.webcam),
  12: CachePinStyle.icon(color: _grey, icon: PhosphorIconsFill.flag),
  13: CachePinStyle.icon(color: _red, icon: PhosphorIconsFill.recycle),
  137: CachePinStyle.icon(
    color: _lightBlue,
    icon: PhosphorIconsFill.globeHemisphereWest,
  ),
  453: CachePinStyle.icon(
    color: _red,
    icon: TablerIcons.circle_letter_m_filled,
  ),
  1304: CachePinStyle.icon(color: _olive, icon: PhosphorIconsFill.crosshair),
  1306: CachePinStyle.icon(color: _purple, icon: PhosphorIconsFill.mapPin),
  1853: CachePinStyle.icon(color: _purple, icon: PhosphorIconsFill.testTube),
  1858: CachePinStyle.icon(color: _blue, icon: PhosphorIconsFill.compass),
  7005: CachePinStyle.icon(
    color: _red,
    icon: TablerIcons.circle_letter_g_filled,
  ),
};

const _unknownStyle = CachePinStyle.icon(
  color: _grey,
  icon: PhosphorIconsFill.dotsThree,
);

CachePinStyle pinStyleFor(int? typeId) => _styles[typeId] ?? _unknownStyle;

/// The glyph a pin or the detail card draws for a cache type.
class CacheGlyph extends StatelessWidget {
  const CacheGlyph({
    super.key,
    required this.style,
    required this.size,
    this.color = Colors.white,
  });

  final CachePinStyle style;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final asset = style.asset;
    if (asset != null) {
      return SvgPicture.asset(
        asset,
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
    }
    return Icon(style.icon, size: size, color: color);
  }
}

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
  const CachePin({
    super.key,
    required this.typeId,
    this.selected = false,
    this.userFound = false,
    this.userDidNotFind = false,
  });

  static const _tailHeight = 6.0;

  /// The visible shape; smaller than the tap box.
  static const size = 34.0;

  /// The transparent box the shape sits in: the tap target.
  static const tapSize = 48.0;

  /// The ring that marks the open cache's pin.
  static const selectedOutline = Color(0xFFE53935);

  final int? typeId;
  final bool selected;
  final bool userFound;
  final bool userDidNotFind;

  @override
  Widget build(BuildContext context) {
    final style = pinStyleFor(typeId);
    final body = size - _tailHeight;
    final glyphSize = body * 0.52;
    final showStatus = userFound || userDidNotFind;
    final statusIcon = userFound
        ? PhosphorIconsFill.smiley
        : PhosphorIconsFill.smileySad;
    final statusColor = userFound ? _green : _blue;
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
            child: CacheGlyph(style: style, size: glyphSize),
          ),
          if (showStatus)
            Positioned(
              right: 0,
              top: 0,
              child: ExcludeSemantics(
                child: Container(
                  width: 14,
                  height: 14,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.black12),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 2),
                    ],
                  ),
                  child: Icon(statusIcon, size: 11, color: statusColor),
                ),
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
