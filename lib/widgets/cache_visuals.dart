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

/// The logged-status colours. The chip text passes 4.5:1 on its tint.
/// Dark theme uses the scheme's primary for the found ink.
const foundFaceColor = _green;
const dnfFaceColor = _red;
const foundChipTextColor = Color(0xFF1B5E20);

/// The white corner badge that marks a logged find or Did Not Find.
///
/// Sized from the glyph it sits on, so the pin, the card's peek row and the
/// list rows all show the same badge at their own scale.
class StatusFace extends StatelessWidget {
  const StatusFace({
    super.key,
    required this.found,
    required this.glyphSize,
    this.semanticLabel,
    this.icon,
    this.color,
    this.elevated = true,
    this.diameter,
  });

  final bool found;

  /// A log that is neither a find nor a DNF overrides the face and its colour.
  final IconData? icon;
  final Color? color;

  /// The shadow lifts the badge off the raster; inside the card it adds noise.
  final bool elevated;

  /// The glyph the badge sits on; the badge is half its size, 11–14dp.
  final double glyphSize;

  /// An explicit badge size, for faces that stand on their own in a list and
  /// are not tied to a glyph.
  final double? diameter;

  /// Read by screen readers where nothing else states the status. The map
  /// pin leaves it null: its marker label already says "found".
  final String? semanticLabel;

  static double sizeFor(double glyphSize) =>
      (glyphSize * 0.5).clamp(11.0, 14.0);

  @override
  Widget build(BuildContext context) {
    final size = diameter ?? sizeFor(glyphSize);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black12),
        boxShadow: elevated
            ? const [BoxShadow(color: Colors.black26, blurRadius: 2)]
            : null,
      ),
      child: Icon(
        icon ??
            (found ? PhosphorIconsFill.smiley : PhosphorIconsFill.smileySad),
        size: size * 0.8,
        color: color ?? (found ? foundFaceColor : dnfFaceColor),
        semanticLabel: semanticLabel,
      ),
    );
  }
}

/// The white corner badge that names a Premium-only cache without saying the
/// viewer is shut out. It shares [StatusFace]'s shape and sizing.
class PremiumMark extends StatelessWidget {
  const PremiumMark({super.key, required this.glyphSize});

  final double glyphSize;

  @override
  Widget build(BuildContext context) => StatusFace(
    found: false,
    icon: PhosphorIconsFill.crown,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    glyphSize: glyphSize,
  );
}

/// The circle's diameter, and the glyph's home.
const cachePinCircleSize = 28.0;

/// How far the point reaches below the circle.
const cachePinTailLength = 9.0;

/// How wide the tail is where it leaves the circle.
const cachePinTailBase = 15.0;

/// The white outline's width.
const cachePinEdge = 2.0;

/// The visible shape's width; smaller than the tap box.
const cachePinWidth = 34.0;

/// The visible shape's height: the circle, the tail, and the half outline
/// that carries the point to the box's bottom edge.
const cachePinHeight =
    cachePinCircleSize + cachePinTailLength + cachePinEdge / 2;

/// The pin's silhouette: the circle with the tail merged into it, so one
/// outline follows the point.
final Path cachePinShape = _buildCachePinShape();

Path _buildCachePinShape() {
  const radius = cachePinCircleSize / 2;
  final circle = Path()
    ..addOval(
      Rect.fromCircle(
        center: const Offset(cachePinWidth / 2, radius),
        radius: radius,
      ),
    );
  const rootY = cachePinCircleSize * 0.70;
  const half = cachePinTailBase / 2;
  final tail = Path()
    ..moveTo(cachePinWidth / 2 - half, rootY)
    ..lineTo(cachePinWidth / 2, cachePinCircleSize + cachePinTailLength)
    ..lineTo(cachePinWidth / 2 + half, rootY)
    ..close();
  return Path.combine(PathOperation.union, circle, tail);
}

/// The outline paint shared by the pin shapes.
Paint cachePinStroke(Color color, double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeJoin = StrokeJoin.round
  ..color = color
  ..strokeWidth = width;

/// The app mark: a solid pin with [child] in its round head, outlined in the
/// theme primary.
class PinMark extends StatelessWidget {
  const PinMark({
    super.key,
    required this.child,
    required this.color,
    required this.height,
  });

  final Widget child;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final width = height * cachePinWidth / cachePinHeight;
    final head = height * cachePinCircleSize / cachePinHeight;
    final art = head * 0.86;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: _PinClipper(),
              child: ColoredBox(color: color),
            ),
          ),
          Positioned(
            top: (head - art) / 2,
            left: (width - art) / 2,
            width: art,
            height: art,
            child: child,
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: _PinOutlinePainter(
                Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => _scaledPinPath(size);

  @override
  bool shouldReclip(_PinClipper oldClipper) => false;
}

class _PinOutlinePainter extends CustomPainter {
  const _PinOutlinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(_scaledPinPath(size), cachePinStroke(color, 3));
  }

  @override
  bool shouldRepaint(_PinOutlinePainter oldDelegate) =>
      oldDelegate.color != color;
}

Path _scaledPinPath(Size size) => cachePinShape.transform(
  Matrix4.diagonal3Values(
    size.width / cachePinWidth,
    size.height / cachePinHeight,
    1,
  ).storage,
);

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
