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

/// The logged-status colours. The face and its chip keep the pin's green and
/// red; the chip text is darker so it passes 4.5:1 on its tint.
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
    final width = height * CachePin._width / CachePin._height;
    final head = height * CachePin._circleSize / CachePin._height;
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

/// The pin's silhouette: the circle with the tail merged into it, so one
/// outline follows the point.
final _pinShape = _buildPinShape();

Path _buildPinShape() {
  const radius = CachePin._circleSize / 2;
  final circle = Path()
    ..addOval(
      Rect.fromCircle(
        center: const Offset(CachePin._width / 2, radius),
        radius: radius,
      ),
    );
  const rootY = CachePin._circleSize * 0.70;
  const half = CachePin._tailBase / 2;
  final tail = Path()
    ..moveTo(CachePin._width / 2 - half, rootY)
    ..lineTo(CachePin._width / 2, CachePin._circleSize + CachePin._tailLength)
    ..lineTo(CachePin._width / 2 + half, rootY)
    ..close();
  return Path.combine(PathOperation.union, circle, tail);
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

  /// The circle's diameter, and the glyph's home.
  static const _circleSize = 28.0;

  /// How far the point reaches below the circle.
  static const _tailLength = 9.0;

  /// How wide the tail is where it leaves the circle.
  static const _tailBase = 15.0;

  /// The white outline's width.
  static const _edge = 2.0;

  /// The visible shape's width; smaller than the tap box.
  static const _width = 34.0;

  /// The visible shape's height: the circle, the tail, and the half outline
  /// that carries the point to the box's bottom edge.
  static const _height = _circleSize + _tailLength + _edge / 2;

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
    final glyphSize = _circleSize * 0.52;
    final showStatus = userFound || userDidNotFind;
    return SizedBox(
      width: _width,
      height: _height,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PinPainter(color: style.color, selected: selected),
            ),
          ),
          Positioned(
            left: (_width - glyphSize) / 2,
            top: (_circleSize - glyphSize) / 2,
            child: CacheGlyph(style: style, size: glyphSize),
          ),
          if (showStatus)
            Positioned(
              right: 0,
              top: 0,
              child: ExcludeSemantics(
                child: StatusFace(found: userFound, glyphSize: _circleSize),
              ),
            )
          else if (premiumOnly)
            Positioned(
              right: 0,
              top: 0,
              child: ExcludeSemantics(
                child: PremiumMark(glyphSize: _circleSize),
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
    canvas.drawPath(_pinShape, Paint()..color = color);
    canvas.drawPath(
      _pinShape,
      _stroke(
        selected ? CachePin.selectedOutline : Colors.white,
        selected ? 4 : CachePin._edge,
      ),
    );
    if (selected) {
      canvas.drawPath(_pinShape, _stroke(Colors.white, 1.5));
    }
  }

  Paint _stroke(Color color, double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..color = color
    ..strokeWidth = width;

  @override
  bool shouldRepaint(_PinPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.selected != selected;
}

class _PinOutlinePainter extends CustomPainter {
  const _PinOutlinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      _scaledPinPath(size),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..color = color
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_PinOutlinePainter oldDelegate) =>
      oldDelegate.color != color;
}

Path _scaledPinPath(Size size) => _pinShape.transform(
  Matrix4.diagonal3Values(
    size.width / CachePin._width,
    size.height / CachePin._height,
    1,
  ).storage,
);
