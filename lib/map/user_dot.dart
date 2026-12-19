import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The user's position on the map: a dot and a direction cone when heading is
/// known. No accuracy circle.
class UserDot extends StatelessWidget {
  const UserDot({
    super.key,
    required this.locked,
    this.heading,
    this.mapRotation = 0,
  });

  /// Whether a fresh fix is behind the dot.
  final bool locked;

  /// Device heading in degrees clockwise from north, or null when unknown.
  final double? heading;

  /// Map rotation in degrees clockwise from north.
  final double mapRotation;

  static const _blue = Color(0xFF1E88E5);
  static const _grey = Color(0xFF9E9E9E);
  static const _size = 96.0;

  @override
  Widget build(BuildContext context) {
    final showCone = locked && heading != null;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: _size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (showCone)
                Transform.rotate(
                  key: const ValueKey('user-heading-cone'),
                  angle: (heading! + mapRotation) * math.pi / 180,
                  child: CustomPaint(
                    key: const ValueKey('user-heading-cone-art'),
                    size: const Size.square(_size),
                    painter: HeadingConePainter(color: _blue),
                  ),
                ),
              Container(
                key: const ValueKey('user-dot'),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: locked ? _blue : _grey,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 3),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A translucent wedge pointing up from the dot's centre.
class HeadingConePainter extends CustomPainter {
  const HeadingConePainter({required this.color});

  final Color color;

  static const _radius = 46.0;
  static const _halfAngle = 28 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final start = -math.pi / 2 - _halfAngle;
    final path = Path()
      ..moveTo(centre.dx, centre.dy)
      ..lineTo(
        centre.dx + _radius * math.cos(start),
        centre.dy + _radius * math.sin(start),
      )
      ..arcTo(
        Rect.fromCircle(center: centre, radius: _radius),
        start,
        _halfAngle * 2,
        false,
      )
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.34),
            color.withValues(alpha: 0.18),
            color.withValues(alpha: 0.04),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(Rect.fromCircle(center: centre, radius: _radius)),
    );
  }

  @override
  bool shouldRepaint(HeadingConePainter oldDelegate) =>
      oldDelegate.color != color;
}
