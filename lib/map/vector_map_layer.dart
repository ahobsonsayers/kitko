import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;

const String openFreeMapStyleUrl =
    'https://tiles.openfreemap.org/styles/bright';
const mapStyleBrightness = Brightness.light;

typedef MapStyleLoader = Future<vt.Style> Function();

Future<vt.Style> loadOpenFreeMapStyle() =>
    vt.StyleReader(uri: openFreeMapStyleUrl).read();

/// Loads the vector map style and draws it as one flutter_map layer.
class VectorMapLayer extends StatefulWidget {
  const VectorMapLayer({super.key, this.loadStyle = loadOpenFreeMapStyle});

  final MapStyleLoader loadStyle;

  @override
  State<VectorMapLayer> createState() => _VectorMapLayerState();
}

class _VectorMapLayerState extends State<VectorMapLayer> {
  vt.Style? _style;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    vt.Style style;
    try {
      style = await widget.loadStyle();
    } on Object {
      // A failed style load is a blank map, like a failed tile load.
      return;
    }
    if (!mounted) {
      style.dispose();
      return;
    }
    setState(() => _style = style);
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
