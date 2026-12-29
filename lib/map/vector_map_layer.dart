import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;

String mapStyleUri(Brightness brightness) => brightness == Brightness.dark
    ? 'asset://assets/styles/dark.json'
    : 'https://tiles.openfreemap.org/styles/bright';

typedef MapStyleLoader = Future<vt.Style> Function(Brightness brightness);

Future<vt.Style> loadMapStyle(Brightness brightness) =>
    vt.StyleReader(uri: mapStyleUri(brightness)).read();

/// Loads the vector map style and draws it as one flutter_map layer.
class VectorMapLayer extends StatefulWidget {
  const VectorMapLayer({super.key, this.loadStyle = loadMapStyle});

  final MapStyleLoader loadStyle;

  @override
  State<VectorMapLayer> createState() => _VectorMapLayerState();
}

class _VectorMapLayerState extends State<VectorMapLayer> {
  vt.Style? _style;
  Brightness? _brightness;
  int _loadId = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (brightness == _brightness) return;
    _brightness = brightness;
    unawaited(_load(brightness));
  }

  Future<void> _load(Brightness brightness) async {
    final loadId = ++_loadId;
    vt.Style style;
    try {
      style = await widget.loadStyle(brightness);
    } on Object {
      // A failed style load is a blank map, like a failed tile load.
      return;
    }
    if (!mounted || loadId != _loadId) {
      style.dispose();
      return;
    }
    final old = _style;
    setState(() => _style = style);
    old?.dispose();
  }

  @override
  void dispose() {
    _style?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = _style;
    if (style == null) return const SizedBox.shrink();
    return vt.VectorTileLayer(
      key: const ValueKey('vector-map-layer'),
      theme: style.theme,
      tileProviders: style.providers,
      rasterSources: style.rasterSources,
      sprites: style.sprites,
      glyphs: style.glyphs,
    );
  }
}
