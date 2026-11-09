import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../api/cache.dart';
import '../api/geocaching_client.dart';
import 'cache_pin.dart';
import 'pin_popup.dart';

/// Thrown by the position loader when the device position is unavailable
/// (permission denied etc.). Its message is shown inline on the map.
class LocationException implements Exception {
  LocationException(this.message);

  final String message;

  @override
  String toString() => message;
}

typedef PositionLoader = Future<({double lat, double lon})> Function();

/// A pin marker that still knows its cache: the cluster bubble counts the
/// types behind it.
class _CacheMarker extends Marker {
  const _CacheMarker({
    required super.point,
    required super.child,
    required super.width,
    required super.height,
    super.alignment,
    required this.cache,
  });

  final Cache cache;
}

/// Map with a pin for every nearby geocache, premium caches included and
/// unmarked.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.client,
    required this.onSessionExpired,
    this.positionLoader,
    this.tileProvider,
  });

  final GeocachingClient client;
  final VoidCallback onSessionExpired;
  final PositionLoader? positionLoader;
  final TileProvider? tileProvider;

  Future<({double lat, double lon})> devicePosition() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      throw LocationException(
        'Location permission denied — enable it to load caches',
      );
    }
    final Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 20),
        ),
      );
    } on LocationServiceDisabledException {
      // Location services switched off on the device: only the user can fix
      // this, so say what to do.
      throw LocationException(
        'Location services are off — turn them on to load caches',
      );
    } on TimeoutException {
      throw LocationException(
        'No position fix in 20s — try again with a clear view of the sky',
      );
    }
    return (lat: position.latitude, lon: position.longitude);
  }

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  /// The camera has to settle before the viewport is searched again: a drag
  /// moves it on every frame.
  static const _idleDelay = Duration(milliseconds: 300);

  final MapController _mapController = MapController();

  Timer? _idleTimer;
  List<Cache> _caches = [];
  ({double lat, double lon})? _center;

  /// The tapped cache and its distance from the user: the card shows this.
  ({Cache cache, double meters})? _selected;

  /// A failed search: retryable on its own.
  String? _searchError;

  /// A failed position load. It has its own field: a successful search must
  /// not clear it, and only a new position request can.
  String? _locationError;

  bool _loaded = false;

  /// The viewport of the last search: an unchanged viewport is not searched
  /// again.
  String? _searchedViewport;

  /// Guards against a slow, earlier search overwriting a newer one: its
  /// pins and its error both belong to a viewport the user has left.
  int _searchSeq = 0;

  /// The cluster layer rebuilds its index whenever this list's identity
  /// changes, so it only changes with the caches or the selection.
  List<Marker> _clusterMarkers = const [];
  Marker? _selectedMarker;

  /// Clusters exist only while quite zoomed out; the default zoom shows pins.
  static const _clusterMaxZoom = 12;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final center = await (widget.positionLoader ?? widget.devicePosition)();
      if (!mounted) return;
      // Centre on the user before searching: a failed search must still
      // leave the map on their position.
      setState(() {
        _center = center;
        _locationError = null;
      });
      // initialCenter is only honored at first build; move the real camera.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.move(LatLng(center.lat, center.lon), 14);
        _scheduleSearch();
      });
    } on SessionExpiredException {
      if (!mounted) return;
      setState(() => _loaded = true);
      widget.onSessionExpired();
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() {
        _locationError = e.message;
        _loaded = true;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _locationError =
            'No position fix in 20s — try again with a clear view of the sky';
        _loaded = true;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _locationError = 'Something went wrong — try again';
        _loaded = true;
      });
    }
  }

  /// Searches the caches inside the visible viewport.
  ///
  /// The query is bounded by the viewport box, so the map carries only the
  /// pins the user can see and the request stays small enough for a phone.
  Future<void> _searchViewport() async {
    final camera = _mapController.camera;
    final size = camera.size;
    if (size.width <= 0 || size.height <= 0) {
      // The map is not laid out yet: there is no viewport to ask for.
      return;
    }
    final bounds = camera.visibleBounds;
    final box = SearchBox(
      maxLat: bounds.north,
      minLon: bounds.west,
      minLat: bounds.south,
      maxLon: bounds.east,
    );
    final viewport = box.queryValue;
    if (_searchedViewport == viewport) return;
    _searchedViewport = viewport;
    final seq = ++_searchSeq;
    try {
      final caches = await widget.client.searchViewport(
        lat: camera.center.latitude,
        lon: camera.center.longitude,
        box: box,
      );
      // A slower, earlier search must not overwrite a newer one.
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _caches = caches;
        _rebuildMarkers();
        _searchError = null;
        _loaded = true;
      });
    } on SessionExpiredException {
      if (!mounted || seq != _searchSeq) return;
      setState(() => _loaded = true);
      widget.onSessionExpired();
    } on http.ClientException {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchError = 'No connection to geocaching.com — check your network';
        _loaded = true;
      });
    } on SearchFailedException catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchError = e.statusCode < 0
            ? 'The website sent a reply we could not read — try again'
            : 'The site answered with an error (HTTP ${e.statusCode}) — try again';
        _loaded = true;
      });
    } on TimeoutException {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchError = 'The request timed out after 20s — try again';
        _loaded = true;
      });
    } on Object {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchError = 'Something went wrong — try again';
        _loaded = true;
      });
    }
  }

  /// Waits for the camera to settle, then searches the new viewport.
  void _scheduleSearch() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleDelay, () {
      if (mounted) _searchViewport();
    });
  }

  /// The camera moved: look for the caches of the new viewport once the
  /// movement stops.
  void _onCameraMoved(MapCamera camera, bool hasGesture) {
    _scheduleSearch();
  }

  /// Splits the caches into clusterable pins and the open card's pin, which
  /// stays out of the clusters so a bubble cannot hide it.
  void _rebuildMarkers() {
    final selected = _selected?.cache;
    _clusterMarkers = [
      for (final c in _caches)
        if (c.geocode != selected?.geocode) _markerFor(c, selected: false),
    ];
    _selectedMarker = selected == null
        ? null
        : _markerFor(selected, selected: true);
  }

  _CacheMarker _markerFor(Cache c, {required bool selected}) {
    return _CacheMarker(
      cache: c,
      point: LatLng(c.lat, c.lon),
      width: CachePin.tapSize,
      height: CachePin.tapSize,
      // The tail tip is the bottom of the box, so the box sits above the
      // coordinate and the pin points at it.
      alignment: Alignment.topCenter,
      child: GestureDetector(
        // One key per pin: the marker itself stays keyless, because the
        // cluster layer already wraps it in a keyed positioned widget.
        key: ValueKey(
          selected ? 'pin-selected-${c.geocode}' : 'pin-${c.geocode}',
        ),
        behavior: HitTestBehavior.opaque,
        onTap: () => _openPopup(c),
        child: Semantics(
          button: true,
          selected: selected,
          label: '${c.name}, ${c.typeName}',
          // The shape is smaller than the tap box: bottom-anchor it so the
          // tip still points at the coordinate.
          child: Align(
            alignment: Alignment.bottomCenter,
            child: CachePin(typeId: c.typeId, selected: selected),
          ),
        ),
      ),
    );
  }

  /// The bubble for a group of pins: their count, coloured by the type most
  /// of them share.
  Widget _clusterBubble(List<Marker> markers) {
    final caches = markers
        .whereType<_CacheMarker>()
        .map((marker) => marker.cache)
        .toList();
    return Semantics(
      button: true,
      label: '${caches.length} caches',
      // The count text is already in the label; without this the node reads
      // "3 caches, 3".
      excludeSemantics: true,
      child: ClusterPin(
        count: caches.length,
        typeId: dominantTypeId(caches.map((cache) => cache.typeId)),
      ),
    );
  }

  void _retry() {
    setState(() {
      _searchError = null;
      _locationError = null;
      _loaded = false;
    });
    _searchedViewport = null;
    if (_center == null) {
      // Without a fix the position is what is missing: ask for it again.
      // The camera keeps its place until a fix arrives.
      _load();
      return;
    }
    // With a fix, retry the search, not the position: the viewport the user
    // chose is still the one to look at.
    _searchViewport();
  }

  void _openPopup(Cache cache) {
    // Without a position fix the camera centre is where the user is
    // looking: the distance is measured from there.
    final origin =
        _center ??
        (
          lat: _mapController.camera.center.latitude,
          lon: _mapController.camera.center.longitude,
        );
    final meters = Geolocator.distanceBetween(
      origin.lat,
      origin.lon,
      cache.lat,
      cache.lon,
    );
    setState(() {
      _selected = (cache: cache, meters: meters);
      _rebuildMarkers();
    });
  }

  void _closePopup() {
    if (_selected == null) return;
    setState(() {
      _selected = null;
      _rebuildMarkers();
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back closes the card first; with no card it leaves the map as before.
      canPop: _selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closePopup();
      },
      child: Scaffold(
        body: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _center != null
                    ? LatLng(_center!.lat, _center!.lon)
                    : const LatLng(0, 0),
                initialZoom: 14,
                onPositionChanged: _onCameraMoved,
                onTap: (_, _) => _closePopup(),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.ahobsonsayers.geocache',
                  tileProvider: widget.tileProvider,
                ),
                MarkerClusterLayerWidget(
                  options: MarkerClusterLayerOptions(
                    // A cluster covers at most this radius on screen.
                    maxClusterRadius: 60,
                    size: const Size.square(ClusterPin.size),
                    padding: const EdgeInsets.all(50),
                    maxZoom: 17,
                    // Clusters exist at this zoom and below.
                    disableClusteringAtZoom: _clusterMaxZoom,
                    zoomToBoundsOnClick: true,
                    spiderfyCluster: false,
                    showPolygon: false,
                    centerMarkerOnClick: false,
                    // The pin keeps its own tap handling and semantics.
                    markerChildBehavior: true,
                    markers: _clusterMarkers,
                    onClusterTap: (_) => _closePopup(),
                    builder: (_, markers) => _clusterBubble(markers),
                  ),
                ),
                // Above the bubbles: an open card's pin must stay visible.
                if (_selectedMarker != null)
                  MarkerLayer(markers: [_selectedMarker!]),
              ],
            ),
            if (!_loaded) const Center(child: CircularProgressIndicator()),
            if (_selected != null)
              Positioned.fill(
                child: PinPopup(
                  key: ValueKey('popup-${_selected!.cache.geocode}'),
                  cache: _selected!.cache,
                  distanceMeters: _selected!.meters,
                  onClose: _closePopup,
                ),
              ),
            // After the card: with the map live behind it, a failed search
            // must still show its message and Retry above the sheet.
            if (_locationError != null || _searchError != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 24,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        // The position error comes first: without a fix the map
                        // cannot centre on the user at all.
                        Expanded(child: Text(_locationError ?? _searchError!)),
                        TextButton(
                          onPressed: _retry,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
