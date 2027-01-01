import 'package:flutter/material.dart';

/// A large red pin marking a searched coordinate.
///
/// The tail tip is the bottom-centre of the shape, so a marker aligned
/// [Alignment.topCenter] points exactly at the coordinate.
class CoordinatePin extends StatelessWidget {
  const CoordinatePin({super.key});

  static const tapSize = 64.0;
  static const shapeWidth = 50.0;
  static const shapeHeight = 60.0;

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: shapeWidth,
      height: shapeHeight,
      child: CustomPaint(painter: _CoordinatePinPainter()),
    );
  }
}

class _CoordinatePinPainter extends CustomPainter {
  const _CoordinatePinPainter();

  static const _fill = Color(0xFFD32F2F);
  static const _radius = 23.0;
  static const _centre = Offset(25, 24);

  Path _shape() {
    final circle = Path()
      ..addOval(Rect.fromCircle(center: _centre, radius: _radius));
    final tail = Path()
      ..moveTo(_centre.dx - 13, 32)
      ..lineTo(_centre.dx, 58)
      ..lineTo(_centre.dx + 13, 32)
      ..close();
    return Path.combine(PathOperation.union, circle, tail);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _shape();
    canvas.drawShadow(path, Colors.black, 3, false);
    canvas.drawPath(path, Paint()..color = _fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3
        ..color = Colors.white,
    );
    canvas.drawCircle(_centre, 8, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_CoordinatePinPainter oldDelegate) => false;
}
