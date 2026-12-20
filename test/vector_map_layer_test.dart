import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_test/flutter_test.dart';
import 'package:geocache/map/vector_map_layer.dart';
import 'package:latlong2/latlong.dart';

class _DisposeRecordingProvider extends vt.VectorTileProvider {
  _DisposeRecordingProvider(this.onDispose);

  final VoidCallback? onDispose;

  @override
  int get maximumZoom => 14;

  @override
  int get minimumZoom => 0;

  @override
  String get cacheKey => 'test';

  @override
  Future<vt.TileResponse> load(
    vt.TileKey tile, {
    vt.CancellationToken? cancellation,
  }) async => const vt.TileResponseNotFound();

  @override
  void dispose() => onDispose?.call();
}

vt.Style emptyStyle({VoidCallback? onDispose}) => vt.Style(
  theme: const vt.Theme(id: 'test', layers: []),
  providers: vt.TileProviders({'test': _DisposeRecordingProvider(onDispose)}),
);

Widget mapWith(Widget layer) => MaterialApp(
  home: FlutterMap(
    options: const MapOptions(initialCenter: LatLng(0, 0)),
    children: [layer],
  ),
);

void main() {
  testWidgets('the layer is blank until the style arrives', (tester) async {
    final style = Completer<vt.Style>();
    await tester.pumpWidget(
      mapWith(VectorMapLayer(loadStyle: () => style.future)),
    );

    expect(find.byKey(const ValueKey('vector-map-layer')), findsNothing);

    style.complete(emptyStyle());
    await tester.pump();

    expect(find.byKey(const ValueKey('vector-map-layer')), findsOneWidget);
  });

  testWidgets('a failed style load leaves the map blank without throwing', (
    tester,
  ) async {
    await tester.pumpWidget(
      mapWith(
        VectorMapLayer(loadStyle: () async => throw StateError('offline')),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('vector-map-layer')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the style is disposed when the layer is removed', (
    tester,
  ) async {
    var disposed = false;
    await tester.pumpWidget(
      mapWith(
        VectorMapLayer(
          loadStyle: () async => emptyStyle(onDispose: () => disposed = true),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('vector-map-layer')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    expect(disposed, isTrue);
  });

  testWidgets('a style arriving after unmount is disposed without setState', (
    tester,
  ) async {
    var disposed = false;
    final style = Completer<vt.Style>();
    await tester.pumpWidget(
      mapWith(VectorMapLayer(loadStyle: () => style.future)),
    );
    await tester.pumpWidget(const SizedBox());

    style.complete(emptyStyle(onDispose: () => disposed = true));
    await tester.pump();

    expect(disposed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
