import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

/// Shows which way north is and puts it back up when tapped.
///
/// The needle follows the camera rotation, not the device heading.
class MapCompass extends StatefulWidget {
  const MapCompass({super.key, required this.controller});

  final MapController controller;

  @override
  State<MapCompass> createState() => _MapCompassState();
}

class _MapCompassState extends State<MapCompass>
    with SingleTickerProviderStateMixin {
  /// The Material minimum tap target.
  static const _size = 48.0;

  static const _dimmed = 0.45;

  static const _resetDuration = Duration(milliseconds: 300);

  late final StreamSubscription<MapEvent> _events;
  late final AnimationController _reset;
  Animation<double>? _turn;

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
  }

  @override
  void dispose() {
    _events.cancel();
    _reset.dispose();
    super.dispose();
  }

  void _onEvent(MapEvent event) {
    if (event is! MapEventRotate) return;
    if (event.camera.rotation == _rotation) return;
    if (!mounted) return;
    setState(() => _rotation = event.camera.rotation);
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
    return Tooltip(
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
                child: Opacity(
                  key: const ValueKey('compass-opacity'),
                  opacity: _northUp ? _dimmed : 1,
                  child: Transform.rotate(
                    key: const ValueKey('compass-needle'),
                    angle: _rotation * math.pi / 180,
                    child: SizedBox.square(
                      dimension: 24,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          Icon(
                            PhosphorIconsFill.compassRose,
                            size: 24,
                            color: theme.colorScheme.onSurface,
                          ),
                          Positioned(
                            bottom: 24,
                            left: 0,
                            right: 0,
                            child: Text(
                              'N',
                              textAlign: TextAlign.center,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontSize: 9,
                                height: 1,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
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
  }
}
