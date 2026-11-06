import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

/// 1×1 transparent PNG so tile loads never hit the network in tests.
final _onePixelTile = () {
  const png =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR4nGP6zwAAAgcBApocMXEAAAAASUVORK5CYII=';
  return Uint8List.fromList(base64Decode(png));
}();

/// Tile provider serving [_onePixelTile]; never touches the network.
class NullTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_onePixelTile);
}
