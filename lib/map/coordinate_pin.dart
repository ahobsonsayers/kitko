import 'package:flutter/material.dart';

import '../widgets/cache_visuals.dart';

/// A red pin marking a searched coordinate, the same size as cache pins.
///
/// The tail tip is the bottom-centre of the shape, so a marker aligned
/// [Alignment.topCenter] points exactly at the coordinate.
class CoordinatePin extends StatelessWidget {
  const CoordinatePin({super.key});

  static const tapSize = 48.0;

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: cachePinWidth,
      height: cachePinHeight,
      child: CustomPaint(painter: _CoordinatePinPainter()),
    );
  }
}

class _CoordinatePinPainter extends CustomPainter {
  const _CoordinatePinPainter();

  static const _fill = Color(0xFFD32F2F);
  static const _centre = Offset(cachePinWidth / 2, cachePinCircleSize / 2);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawShadow(cachePinShape, Colors.black, 3, false);
    canvas.drawPath(cachePinShape, Paint()..color = _fill);
    canvas.drawPath(cachePinShape, cachePinStroke(Colors.white, cachePinEdge));
    canvas.drawCircle(_centre, 5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_CoordinatePinPainter oldDelegate) => false;
}
