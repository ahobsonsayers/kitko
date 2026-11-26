import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

/// Points north and resets it when tapped. The needle follows the camera
/// rotation, not the device heading, and is hidden while north is up.
class MapCompass extends StatefulWidget {
  const MapCompass({super.key, required this.controller});

  final MapController controller;

  @override
  State<MapCompass> createState() => _MapCompassState();
}

class _MapCompassState extends State<MapCompass> with TickerProviderStateMixin {
  /// The Material minimum tap target.
  static const _size = 48.0;

  /// How long the compass waits after the map settles into a state: before
  /// leaving north, and before appearing off it.
  static const _linger = Duration(milliseconds: 150);

  static const _fade = Duration(milliseconds: 150);

  static const _resetDuration = Duration(milliseconds: 300);

  late StreamSubscription<MapEvent> _events;
  late final AnimationController _reset;
  late final AnimationController _fadeController;
  Animation<double>? _turn;
  Timer? _leaveTimer;
  Timer? _appearTimer;

  double _rotation = 0;

  /// Rotation folded into [-180, 180): multiples of a full turn read as 0.
  double get _normalized => ((_rotation + 180) % 360) - 180;

  bool get _northUp => _normalized.abs() < 0.5;

  @override
  void initState() {
    super.initState();
    _events = widget.controller.mapEventStream.listen(_onEvent);
    _reset = AnimationController(vsync: this, duration: _resetDuration)
      ..addListener(_onTick);
    _fadeController = AnimationController(
      vsync: this,
      duration: _fade,
      value: _northUp ? 0 : 1,
    );
  }

  @override
  void didUpdateWidget(MapCompass old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _events.cancel();
      _events = widget.controller.mapEventStream.listen(_onEvent);
    }
  }

  @override
  void dispose() {
    _leaveTimer?.cancel();
    _appearTimer?.cancel();
    _events.cancel();
    _reset.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  void _onEvent(MapEvent event) {
    if (event is! MapEventRotate) return;
    if (event.camera.rotation == _rotation) return;
    if (!mounted) return;
    setState(() => _rotation = event.camera.rotation);
    _followNorth();
  }

  /// Shown off north and gone on it, each after the same wait.
  void _followNorth() {
    if (_northUp) {
      _appearTimer?.cancel();
      _appearTimer = null;
      _leaveTimer ??= Timer(_linger, () {
        _leaveTimer = null;
        if (mounted) _fadeController.reverse();
      });
      return;
    }
    _leaveTimer?.cancel();
    _leaveTimer = null;
    _appearTimer ??= Timer(_linger, () {
      _appearTimer = null;
      if (mounted) _fadeController.forward();
    });
  }

  void _onTick() {
    final turn = _turn;
    if (turn == null) return;
    final camera = widget.controller.camera;
    widget.controller.moveAndRotate(camera.center, camera.zoom, turn.value);
  }

  void _resetToNorth() {
    final from = widget.controller.camera.rotation;
    // The short way: 350° turns forward 10°, not back 350°.
    final to = (from / 360).roundToDouble() * 360;
    if (to == from) return;
    _turn = Tween(
      begin: from,
      end: to,
    ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_reset);
    _reset.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _fadeController,
      builder: (context, _) {
        // Tappable from the first frame off north, even while the fade starts
        // at zero: the button is needed before the fade completes.
        final shown = !_northUp || _fadeController.value > 0;
        return IgnorePointer(
          key: const ValueKey('compass-hidden'),
          ignoring: !shown,
          child: ExcludeSemantics(
            excluding: !shown,
            child: Opacity(
              key: const ValueKey('compass-opacity'),
              opacity: _fadeController.value,
              child: Tooltip(
                message: 'Reset map to north',
                excludeFromSemantics: true,
                child: Semantics(
                  button: true,
                  label: 'Reset map to north',
                  onTap: _resetToNorth,
                  excludeSemantics: true,
                  child: Material(
                    color: theme.colorScheme.surface,
                    elevation: 3,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const ValueKey('map-compass'),
                      customBorder: const CircleBorder(),
                      onTap: _resetToNorth,
                      child: SizedBox.square(
                        dimension: _size,
                        child: Center(
                          child: Transform.rotate(
                            key: const ValueKey('compass-needle'),
                            angle: _rotation * math.pi / 180,
                            child: CustomPaint(
                              key: const ValueKey('compass-needle-art'),
                              size: const Size.square(24),
                              painter: CompassNeedlePainter(
                                north: const Color(0xFFD32F2F),
                                south: Colors.white,
                                outline: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A compass needle: red towards north, white towards south. The outline is
/// what keeps the white half visible on a light button.
class CompassNeedlePainter extends CustomPainter {
  const CompassNeedlePainter({
    required this.north,
    required this.south,
    required this.outline,
  });

  final Color north;
  final Color south;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final half = size.width / 2;
    final centre = Offset(half, half);
    final tip = half * 0.92;
    final waist = half * 0.30;

    Path leaf(double sign) => Path()
      ..moveTo(centre.dx, centre.dy + sign * tip)
      ..lineTo(centre.dx + waist, centre.dy)
      ..lineTo(centre.dx - waist, centre.dy)
      ..close();

    final up = leaf(-1);
    final down = leaf(1);

    // The shared waist edge stays unstroked, so the halves meet without a
    // dark seam across the middle.
    Path edgeOf(double sign) => Path()
      ..moveTo(centre.dx - waist, centre.dy)
      ..lineTo(centre.dx, centre.dy + sign * tip)
      ..lineTo(centre.dx + waist, centre.dy);

    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeJoin = StrokeJoin.round
      ..color = outline;

    canvas
      ..drawPath(up, Paint()..color = north)
      ..drawPath(down, Paint()..color = south)
      ..drawPath(edgeOf(-1), edge)
      ..drawPath(edgeOf(1), edge);
  }

  @override
  bool shouldRepaint(CompassNeedlePainter old) =>
      old.north != north || old.south != south || old.outline != outline;
}
