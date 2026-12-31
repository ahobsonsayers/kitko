import 'package:kitko/map/map_view_store.dart';

/// A store that keeps the view in memory, for host tests.
class FakeViewStore implements MapViewStore {
  FakeViewStore([this.stored]);

  MapView? stored;
  int saves = 0;

  @override
  Future<MapView?> read() async => stored;

  @override
  Future<void> save(MapView view) async {
    stored = view;
    saves++;
  }

  @override
  Future<void> clear() async {
    stored = null;
  }
}
