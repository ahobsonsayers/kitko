import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_animations/flutter_map_animations.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:phosphor_glyphs/phosphor_glyphs.dart';

import '../api/cache.dart';
import '../api/error_message.dart';
import '../api/geocaching_client.dart';
import '../format/coordinates.dart';
import '../theme/motion.dart';
import '../theme/scroll_feel.dart';
import '../widgets/error_retry_row.dart';
import 'cache_filter.dart';
import 'cache_filter_sheet.dart';
import 'cache_pin.dart';
import 'coordinate_pin.dart';
import 'device_heading.dart';
import 'loading_pill.dart';
import 'locate_button.dart';
import 'map_cache_list.dart';
import 'map_compass.dart';
import 'map_credit.dart';
import 'map_filter_button.dart';
import 'map_focus.dart';
import 'map_mode_switch.dart';
import 'map_reference.dart';
import 'map_view_store.dart';
import 'pin_popup.dart';
import 'rate_limit_banner.dart';
import 'loaded_cache_store.dart';
import 'user_dot.dart';
import 'vector_map_layer.dart';

/// Thrown by the position loader when the device position is unavailable
/// (permission denied etc.). Its message is shown inline on the map.
class LocationException implements Exception {
  LocationException(this.message);

  final String message;

  @override
  String toString() => message;
}

typedef PositionFix = ({double lat, double lon, DateTime at});

typedef PositionStream = Stream<PositionFix> Function();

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
    this.visible = true,
    this.positionStream,
    this.mapLayer,
    this.initialView,
    this.viewStore,
    this.mapReference,
    this.focus,
    this.headingStream,
    this.cacheStore,
  });

  final GeocachingClient client;
  final VoidCallback onSessionExpired;

  /// Whether the map tab is the one on screen.
  final bool visible;
  final PositionStream? positionStream;

  /// Test seam for the map's base layer; production uses [VectorMapLayer].
  final Widget? mapLayer;

  /// Where the map was last left; the map opens here before any fix.
  final MapView? initialView;

  /// Where the map centre is kept when the app goes to the background.
  final MapViewStore? viewStore;

  /// The position shared with the search and account tabs.
  final MapReference? mapReference;

  /// Asks this map to show a cache chosen in another tab.
  final MapFocusController? focus;

  /// The device compass stream, or null to use the real sensor.
  final HeadingStream? headingStream;

  /// Loaded map areas shared across settles, or null for a fresh store.
  final LoadedCacheStore? cacheStore;

  Stream<PositionFix> devicePositions() async* {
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
    try {
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          yield (lat: last.latitude, lon: last.longitude, at: last.timestamp);
        }
      } on Object {
        // A missing cache must not stop live fixes.
      }
      await for (final position in Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          // Android's fused provider defaults to a 5 s interval.
          distanceFilter: 5,
        ),
      )) {
        yield (
          lat: position.latitude,
          lon: position.longitude,
          at: position.timestamp,
        );
      }
    } on LocationServiceDisabledException {
      // Location services switched off on the device: only the user can fix
      // this, so say what to do.
      throw LocationException(
        'Location services are off — turn them on to load caches',
      );
    }
  }

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final AnimatedMapController _animated;

  MapController get _mapController => _animated.mapController;

  /// The one zoom the map opens and follows the fix at.
  static const _zoom = 14.0;
  static const _coordinateZoom = 16.0;

  /// The flight to a new fix: short enough to read as a pan, not a loading
  /// state.
  static const _panDuration = Duration(milliseconds: 300);

  /// A head start for the tiles of a stored view before its caches are asked
  /// for. flutter_map has no tile-load-complete callback.
  static const _tileHeadStart = Duration(milliseconds: 700);

  /// A beat after the map stops before asking for pins, so a pause at the end
  /// of a drag does not start a request the next move will make stale.
  static const _settleDelay = Duration(milliseconds: 200);

  /// The pending stored-view search.
  Timer? _savedViewSearch;

  /// The pending pin search after a camera settle.
  Timer? _settleSearch;

  List<Cache> _caches = [];
  ({double lat, double lon})? _center;

  bool _showList = false;
  bool _cardExpanded = false;
  ({double lat, double lon})? _listOrigin;
  bool _listOriginUsedFix = false;

  /// The local filter applied to loaded caches on the map and in List.
  CacheFilter _filter = const CacheFilter();

  /// The last fix: drawn as a dot and the target of every locate tap.
  ({double lat, double lon})? _userPosition;

  StreamSubscription<PositionFix>? _positionSub;
  StreamSubscription<double?>? _headingSub;
  final ValueNotifier<double?> _heading = ValueNotifier(null);
  final ValueNotifier<double> _mapRotation = ValueNotifier(0);

  /// A fresh fix is behind the dot.
  bool _hasCurrentFix = false;
  bool _foreground = true;

  /// The camera has a home from a stored view or a fresh fix.
  bool _cameraPlaced = false;

  /// Whether new fixes should keep the camera on the user.
  bool _followLocation = true;

  /// The tapped cache and its distance from the user: the card shows this.
  ({Cache cache, double? meters})? _selected;

  /// A searched coordinate pin, separate from cache markers.
  LatLng? _coordinatePin;

  /// A failed search: retryable on its own.
  String? _searchError;

  /// Whether the current error can be closed without retrying. Only a second
  /// rate limit offers that: it is a wait, not a broken search.
  bool _errorDismissible = false;

  /// While set, the site refused searches and no request is sent.
  DateTime? _rateLimitedUntil;

  /// The one automatic retry of a rate-limit episode.
  Timer? _rateLimitRetry;

  /// Increases with every rate limit, so a fresh warning restarts its timer.
  int _rateLimitEpisode = 0;

  bool _showRateLimitBanner = false;

  /// Whether the quiet retry of this episode has already been armed.
  bool _autoRetryUsed = false;

  /// A failed position load. It has its own field: a successful search must
  /// not clear it, and only a new position request can.
  String? _locationError;

  /// A search is in flight: the pill spins and no second request is sent.
  bool _searching = false;

  /// Any viewport request is in flight, including a quiet refresh.
  bool _fetching = false;

  /// No pins have landed yet: the pill spins from the first frame.
  bool _awaitingFirstPins = true;

  /// A camera flight this widget runs is in the air: it settles when it
  /// lands.
  bool _panning = false;

  /// Where the last flight was going: the camera reports its arrival.
  LatLng? _flyTarget;

  /// A two-finger gesture is down: the camera is mid-move, not settled.
  bool _pinching = false;

  /// The last gesture moved the camera: a tap does not settle a search.
  bool _gestureMoved = false;

  /// A fling is gliding: the lift position is not where the user stopped.
  bool _flinging = false;

  /// A single finger is dragging the map.
  bool _dragging = false;
  Offset _panStart = Offset.zero;
  Offset _panLast = Offset.zero;
  VelocityTracker? _velocity;

  Simulation? _flingSim;
  Ticker? _flingTicker;
  double _flingX = 0;
  Offset _flingDirection = Offset.zero;

  /// The camera the last move report described: a compass turn changes the
  /// rotation alone and settles nothing.
  LatLng? _lastCentre;
  double? _lastZoom;

  /// Whether the user moved the camera themselves; their view is worth
  /// saving even before any fix has arrived.
  bool _cameraChosen = false;

  /// Loaded viewport answers for the app run.
  late final LoadedCacheStore _store;

  /// A search asks for this many visible viewports: panning inside the
  /// answer needs no new request.
  static const _viewportScale = 3.0;

  /// The cluster layer rebuilds its index whenever this list's identity
  /// changes, so it only changes with the caches, the selection or the ground
  /// the markers cover.
  List<Marker> _clusterMarkers = const [];
  Marker? _selectedMarker;

  /// How far past the screen a pin becomes a marker, as a multiple of the
  /// visible span. Most of a 3x search answer lies off screen.
  static const _markerMargin = 1.5;

  /// The ground [_clusterMarkers] was built for. Pins outside it are kept in
  /// [_caches] but not built as markers.
  SearchBox? _markerBox;
  double? _markerZoom;

  /// Clusters exist only while quite zoomed out; the default zoom shows pins.
  static const _clusterMaxZoom = 12;

  /// Every gesture is handled here: Flutter's scale recogniser waits for an
  /// 18 px or 5% movement, which reads as a dead zone. Double-tap zoom stays
  /// with flutter_map; pan, fling and pinch are ours. Its drag, fling and
  /// double-tap-drag are off: they would move the camera a second time under
  /// the same gesture, and flutter_map has no signal to hold ours back.
  static const _mapInteractions = InteractionOptions(
    flags:
        InteractiveFlag.all &
        ~InteractiveFlag.drag &
        ~InteractiveFlag.flingAnimation &
        ~InteractiveFlag.doubleTapDragZoom &
        ~InteractiveFlag.pinchZoom &
        ~InteractiveFlag.pinchMove &
        ~InteractiveFlag.rotate,
  );

  /// Twist that starts rotating, in degrees.
  static const _pinchRotateStart = 5.0;

  /// Span or centroid movement before zoom and two-finger pan start, in
  /// logical pixels: Android's touch slop. The slop is discarded when a
  /// channel starts, so the map does not jump.
  static const _pinchSlop = 4.0;

  /// Finger travel before a pan starts, in logical pixels: Android's touch
  /// slop. The move that crosses it applies the excess, so the map follows.
  static const _panSlop = 8.0;

  final Map<int, Offset> _fingers = {};
  double? _pinchStartSpan;
  double? _pinchStartAngle;
  double? _pinchStartZoom;
  double? _pinchStartRotation;
  Offset? _pinchStartCentroid;
  LatLng? _pinchAnchor;
  bool _pinchStarted = false;
  bool _pinchZooms = false;
  bool _pinchRotates = false;
  double _pinchLastTurn = 0;

  /// Consecutive updates where the line turned further: a pan leaves the line
  /// parallel once both fingers catch up, a twist keeps turning it.
  int _pinchTurnSteps = 0;

  @override
  void initState() {
    super.initState();
    _store = widget.cacheStore ?? LoadedCacheStore();
    _caches = _store.allCaches();
    if (_caches.isNotEmpty) _awaitingFirstPins = false;
    _animated = AnimatedMapController(
      vsync: this,
      cancelPreviousAnimations: true,
    );
    final view = widget.initialView;
    if (view != null) {
      widget.mapReference?.centre = (lat: view.lat, lon: view.lon);
    }
    widget.focus?.addListener(_onFocusRequested);
    WidgetsBinding.instance.addObserver(this);
    _cameraPlaced = widget.initialView != null;
    _foreground = true;
    if (widget.visible) _startStream();
  }

  @override
  void didUpdateWidget(MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) _syncStream();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.focus?.removeListener(_onFocusRequested);
    _positionSub?.cancel();
    _headingSub?.cancel();
    _heading.dispose();
    _mapRotation.dispose();
    _rateLimitRetry?.cancel();
    _savedViewSearch?.cancel();
    _cancelSettleSearch();
    _flingTicker?.dispose();
    _animated.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _saveView();
      if (_foreground) {
        _foreground = false;
        _syncStream();
      }
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _syncStream();
    }
  }

  /// Keeps the centre for the next launch. Zoom and rotation are not stored.
  void _saveView() {
    final store = widget.viewStore;
    if (store == null) return;
    try {
      final camera = _mapController.camera;
      if (camera.size.width <= 0) return;
      // The camera still sits on the neutral placeholder: there is no view to
      // keep. `_center` alone is not enough — a fix that resolves while the app
      // is backgrounded has not moved the camera yet.
      if (widget.initialView == null &&
          !_cameraChosen &&
          camera.center == const LatLng(0, 0)) {
        return;
      }
      unawaited(
        store.save((lat: camera.center.latitude, lon: camera.center.longitude)),
      );
    } on Object {
      // Not rendered yet: there is nothing to remember.
    }
  }

  void _onMapReady() {
    // The first camera report may only place the map: remember where.
    final camera = _mapController.camera;
    if (camera.size.width > 0) {
      _lastCentre = camera.center;
      _lastZoom = camera.zoom;
    }
    // Let the stored view's tiles paint before asking for its caches.
    if (widget.initialView == null) return;
    _savedViewSearch?.cancel();
    _savedViewSearch = Timer(_tileHeadStart, () {
      if (mounted) _onSettled();
    });
  }

  void _startStream() {
    if (_positionSub != null) return;
    _hasCurrentFix = false;
    _positionSub = (widget.positionStream ?? widget.devicePositions)().listen(
      _onPosition,
      onError: _onStreamError,
      onDone: _onStreamDone,
      cancelOnError: true,
    );
  }

  void _stopStream() {
    _positionSub?.cancel();
    _positionSub = null;
    _hasCurrentFix = false;
  }

  void _syncStream() {
    final shouldRun = widget.visible && _foreground;
    if (shouldRun && _positionSub == null) {
      setState(_startStream);
    } else if (!shouldRun && _positionSub != null) {
      setState(_stopStream);
    }
    _syncHeading();
  }

  void _syncHeading() {
    final shouldRun = widget.visible && _foreground && _hasCurrentFix;
    if (shouldRun && _headingSub == null) {
      _heading.value = null;
      final sub = (widget.headingStream ?? deviceHeading)().listen(
        (heading) => _heading.value = heading,
        onError: (Object _) {
          _heading.value = null;
          _headingSub = null;
        },
        onDone: () {
          _heading.value = null;
          _headingSub = null;
        },
        cancelOnError: true,
      );
      _headingSub = sub;
    } else if (!shouldRun && _headingSub != null) {
      _headingSub?.cancel();
      _headingSub = null;
      _heading.value = null;
    }
  }

  void _onPosition(PositionFix fix) {
    if (!mounted || _positionSub == null) return;
    final fresh =
        DateTime.now().difference(fix.at) < const Duration(seconds: 10);
    if (fresh) _cameraPlaced = true;
    final point = (lat: fix.lat, lon: fix.lon);
    setState(() {
      _center = point;
      _userPosition = point;
      _locationError = null;
      _hasCurrentFix = fresh;
      if (_showList && !_listOriginUsedFix) {
        _listOrigin = point;
        _listOriginUsedFix = true;
      }
    });
    widget.mapReference?.user = point;
    if (_followLocation) _followFix(fix);
    _syncHeading();
  }

  /// Moves the camera with a fix while the user has not taken the map over.
  void _followFix(PositionFix fix) {
    if (!_followLocation) return;
    final target = LatLng(fix.lat, fix.lon);
    MapCamera? camera;
    try {
      camera = _mapController.camera;
    } on Object {
      camera = null;
    }
    if (camera == null || camera.size.width <= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _followLocation) _moveFollow(target);
      });
      return;
    }
    _moveFollow(target);
  }

  void _moveFollow(LatLng target) {
    final camera = _mapController.camera;
    if (camera.center == target) return;
    if (_panning) {
      _animated.stopAnimations();
      _panning = false;
      _flyTarget = null;
    }
    _mapController.move(target, camera.zoom);
    _onSettled();
  }

  void _onStreamError(Object error) {
    if (!mounted) return;
    final message = switch (error) {
      LocationException e => e.message,
      LocationServiceDisabledException() =>
        'Location services are off — turn them on to load caches',
      _ => 'Something went wrong — try again',
    };
    final placed = _cameraPlaced;
    _positionSub = null;
    setState(() {
      _hasCurrentFix = false;
    });
    _syncHeading();
    if (!placed) _reportLocationError(message);
  }

  void _onStreamDone() {
    if (!mounted) return;
    _positionSub = null;
    setState(() {
      _hasCurrentFix = false;
    });
    _syncHeading();
  }

  /// A failed fix is only worth a card when the map has nowhere to sit.
  void _reportLocationError(String message) {
    setState(() {
      _locationError = message;
      _awaitingFirstPins = false;
    });
  }

  /// The visible viewport as a search box, or null before the map is laid
  /// out.
  SearchBox? _visibleBox(MapCamera camera) {
    final size = camera.size;
    if (size.width <= 0 || size.height <= 0) return null;
    final bounds = camera.visibleBounds;
    return SearchBox(
      maxLat: bounds.north,
      minLon: bounds.west,
      minLat: bounds.south,
      maxLon: bounds.east,
    );
  }

  void _cancelSettleSearch() {
    _settleSearch?.cancel();
    _settleSearch = null;
  }

  /// The camera stopped: show the pins already known for this view, or ask
  /// for the ones on screen.
  void _onSettled() {
    if (!mounted || _flinging || _dragging || _pinching || _panning) return;
    final camera = _mapController.camera;
    final visible = _visibleBox(camera);
    if (visible == null) return;
    if (_markerBox == null ||
        _markerZoom != camera.zoom ||
        !_markerBox!.contains(visible)) {
      _markerBox = visible.expanded(_markerMargin);
      _markerZoom = camera.zoom;
      setState(_rebuildMarkers);
    }
    final now = DateTime.now();
    final plan = _store.fetchPlan(visible, now);
    final need = plan.need;
    if (need == CacheFetchNeed.none) {
      _cancelSettleSearch();
      _settleLoader();
      if (_searchError != null) {
        setState(() => _searchError = null);
      }
      return;
    }
    if (_showList) return;
    if (_fetching) return;
    // Pins are clustered here, so a wider answer would spend a request on
    // pins the user cannot read yet. Wait for a zoom in.
    if (camera.zoom <= _clusterMaxZoom) {
      _settleLoader();
      return;
    }
    // Cached ground above still renders during a cool-down; only the network
    // call is held back.
    if (_rateLimitedUntil != null) {
      _settleLoader();
      return;
    }
    final showLoader = need == CacheFetchNeed.visible;
    final hasCachedPins = _store.cachesIn(visible).isNotEmpty;
    final origin = showLoader && hasCachedPins
        ? (plan.missing ?? camera.center)
        : camera.center;
    _cancelSettleSearch();
    _settleSearch = Timer(_settleDelay, () {
      _settleSearch = null;
      if (!mounted) return;
      unawaited(_search(visible, origin, showLoader: showLoader));
    });
  }

  /// Stops the loader: the search it was for can no longer happen.
  void _settleLoader() {
    if (!_searching && !_awaitingFirstPins) return;
    setState(() {
      _searching = false;
      _awaitingFirstPins = false;
    });
  }

  /// Asks for the caches inside [view], centred on [origin].
  ///
  /// The query asks for a box larger than [view], so a pan inside that ground
  /// needs no new request.
  Future<void> _search(
    SearchBox view,
    LatLng origin, {
    required bool showLoader,
  }) async {
    _cancelSettleSearch();
    final box = view.expanded(_viewportScale);
    setState(() {
      _fetching = true;
      if (showLoader) {
        _searching = true;
        _searchError = null;
      }
    });
    try {
      final answer = await widget.client.searchViewport(
        lat: origin.latitude,
        lon: origin.longitude,
        box: box,
      );
      if (!mounted) return;
      final caches = answer.caches;
      final now = DateTime.now();
      // The site answers with the nearest caches first: a capped answer holds
      // only the pins near its origin, not the whole box.
      if (answer.capped) {
        _store.storeCapped(
          view: view,
          box: box,
          origin: origin,
          caches: caches,
          now: now,
        );
      } else {
        _store.storeComplete(box: box, caches: caches, now: now);
      }
      final camera = _mapController.camera;
      _store.trim(
        keep: _visibleBox(camera) ?? view,
        keepGeocode: _selected?.cache.geocode,
      );
      setState(() {
        _caches = _store.allCaches();
        _rebuildMarkers();
        _fetching = false;
        _searching = false;
        _awaitingFirstPins = false;
        _autoRetryUsed = false;
        _searchError = null;
      });
      // Show the answer if it covers the view, and catch up if the user has
      // moved on while it was in flight.
      _onSettled();
    } on SessionExpiredException {
      if (!mounted) return;
      setState(() {
        _fetching = false;
        _searching = false;
        _awaitingFirstPins = false;
      });
      widget.onSessionExpired();
    } on RateLimitedException catch (e) {
      if (!mounted) return;
      setState(() {
        _fetching = false;
        if (showLoader) {
          _searching = false;
          _awaitingFirstPins = false;
        }
      });
      if (showLoader) {
        _onRateLimited(e.retryAfter);
      } else {
        _coolDownQuietly(e.retryAfter);
      }
    } on Object catch (error) {
      _searchFailed(requestErrorMessage(error), showLoader: showLoader);
    }
  }

  void _coolDownQuietly(Duration retryAfter) {
    if (!mounted) return;
    setState(() {
      _rateLimitedUntil = DateTime.now().add(retryAfter);
    });
    _rateLimitRetry?.cancel();
    _rateLimitRetry = Timer(retryAfter, () {
      if (!mounted) return;
      setState(() => _rateLimitedUntil = null);
      _onSettled();
    });
  }

  void _searchFailed(String message, {bool showLoader = true}) {
    if (!mounted) return;
    setState(() {
      if (showLoader) {
        _searchError = message;
        _errorDismissible = false;
      }
      _fetching = false;
      _searching = false;
      _awaitingFirstPins = false;
    });
  }

  /// The site refused the search.
  ///
  /// The first refusal of an episode gets a warning and one quiet retry; a
  /// second one leaves a card the user can close, because waiting is the only
  /// fix and the map must stay usable.
  void _onRateLimited(Duration retryAfter) {
    if (_autoRetryUsed) {
      setState(() {
        _showRateLimitBanner = false;
        _searchError = 'Geocaching.com is still refusing searches — wait a minute, then retry';
        _errorDismissible = true;
      });
      return;
    }
    setState(() {
      _autoRetryUsed = true;
      _searchError = null;
      _errorDismissible = false;
      _showRateLimitBanner = true;
      _rateLimitEpisode++;
      _rateLimitedUntil = DateTime.now().add(retryAfter);
    });
    _rateLimitRetry?.cancel();
    _rateLimitRetry = Timer(retryAfter, () {
      if (!mounted) return;
      _rateLimitedUntil = null;
      _onSettled();
    });
  }

  /// Closes the rate-limit card. A new episode starts on the next attempt.
  void _dismissSearchError() {
    setState(() {
      _searchError = null;
      _errorDismissible = false;
      _autoRetryUsed = false;
    });
  }

  void _showRateLimitDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Slow down'),
        content: const Text(
          'Geocaching.com is refusing searches for a short while. '
          'The app will try again by itself.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// The camera moved: nothing happens mid-move. A gesture settles when it
  /// ends, a flight this widget runs when it lands.
  void _onCameraMoved(MapCamera camera, bool hasGesture) {
    if (hasGesture) {
      _followLocation = false;
      _cameraChosen = true;
      // A gesture interrupts any flight: its own end settles the search.
      _panning = false;
      _flyTarget = null;
    }
    widget.mapReference?.centre = (
      lat: camera.center.latitude,
      lon: camera.center.longitude,
    );
    if (_panning && camera.center == _flyTarget) {
      _panning = false;
      _flyTarget = null;
      _onSettled();
      return;
    }
    final lastCentre = _lastCentre;
    final lastZoom = _lastZoom;
    _lastCentre = camera.center;
    _lastZoom = camera.zoom;
    // The first report places the camera; a compass turn changes only the
    // rotation.
    if (lastCentre == null) return;
    if (lastCentre == camera.center && lastZoom == camera.zoom) return;
    _cancelSettleSearch();
    if (hasGesture) return;
    _onSettled();
  }

  /// flutter_map reports a fling at these points; a drag's move end comes
  /// just before its fling start, so the microtask separates the two.
  void _onMapEvent(MapEvent event) {
    if (event is MapEventRotate) {
      _mapRotation.value = event.camera.rotation;
    }
    switch (event) {
      case MapEventFlingAnimationStart():
        _flinging = true;
      case MapEventFlingAnimationEnd():
        _flinging = false;
        _onSettled();
      case MapEventMoveEnd():
        scheduleMicrotask(() {
          if (!_flinging) _onSettled();
        });
      case MapEventDoubleTapZoomEnd():
        _onSettled();
      default:
        break;
    }
  }

  void _onPointerDown(PointerDownEvent event, LatLng _) {
    if (_fingers.isEmpty) {
      _stopFling();
      // A running flight would keep moving the camera under the finger. The
      // view it stopped on is the one to search.
      if (_panning) {
        _animated.stopAnimations();
        _panning = false;
        _flyTarget = null;
        _onSettled();
      }
      _gestureMoved = false;
      _panStart = _panLast = event.localPosition;
      _dragging = false;
      _velocity = VelocityTracker.withKind(event.kind);
    }
    _fingers[event.pointer] = event.localPosition;
    if (_fingers.length == 2) {
      _stopPan();
      _pinching = true;
      _startPinch();
    }
  }

  void _onPointerMove(PointerMoveEvent event, LatLng _) {
    if (!_fingers.containsKey(event.pointer)) return;
    _fingers[event.pointer] = event.localPosition;
    if (_fingers.length == 1) {
      _updatePan(event);
    } else if (_fingers.length == 2) {
      _updatePinch();
    }
  }

  void _onPointerUp(PointerUpEvent event, LatLng _) =>
      _removeFinger(event.pointer);

  void _onPointerCancel(PointerCancelEvent event, LatLng _) =>
      _removeFinger(event.pointer, canceled: true);

  /// Moves the camera with the finger, one for one, after [_panSlop].
  void _updatePan(PointerMoveEvent event) {
    if (!_dragging) {
      final fromStart = event.localPosition - _panStart;
      if (fromStart.distance < _panSlop) return;
      _startPan(fromStart / fromStart.distance);
    }
    _velocity?.addPosition(event.timeStamp, event.localPosition);
    final camera = _mapController.camera;
    final delta = _rotate(_panLast - event.localPosition, camera.rotationRad);
    _panLast = event.localPosition;
    _followLocation = false;
    _gestureMoved = true;
    _cameraChosen = true;
    _mapController.move(
      camera.unprojectAtZoom(camera.projectAtZoom(camera.center) + delta),
      camera.zoom,
    );
  }

  /// Starts panning on the far side of the slop, so the move that crosses it
  /// applies its excess instead of a jump.
  void _startPan(Offset direction) {
    _dragging = true;
    _panning = false;
    _flyTarget = null;
    _stopFling(settle: false);
    _panLast = _panStart + direction * _panSlop;
  }

  void _stopPan() {
    _dragging = false;
    _velocity = null;
  }

  /// Android's fling: the same deceleration model as a scrolling list.
  void _startFling(Offset velocity) {
    final speed = velocity.distance;
    _flinging = true;
    _flingDirection = velocity / speed;
    _flingSim = ClampingScrollSimulation(
      position: 0,
      velocity: speed,
      friction: kFlingFriction,
    );
    _flingX = 0;
    _flingTicker?.dispose();
    _flingTicker = createTicker(_onFlingTick)..start();
  }

  void _onFlingTick(Duration elapsed) {
    final sim = _flingSim;
    if (sim == null) return;
    final t = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final x = sim.x(t);
    final step = x - _flingX;
    _flingX = x;
    if (step != 0) {
      final camera = _mapController.camera;
      final delta = _rotate(-_flingDirection * step, camera.rotationRad);
      _mapController.move(
        camera.unprojectAtZoom(camera.projectAtZoom(camera.center) + delta),
        camera.zoom,
      );
    }
    if (sim.isDone(t)) _stopFling();
  }

  /// Stops the glide where it is; a settle finishes the search.
  void _stopFling({bool settle = true}) {
    _flingTicker?.stop(canceled: true);
    _flingTicker?.dispose();
    _flingTicker = null;
    _flingSim = null;
    if (!_flinging) return;
    _flinging = false;
    if (settle) _onSettled();
  }

  void _removeFinger(int pointer, {bool canceled = false}) {
    _fingers.remove(pointer);
    if (_fingers.length == 2) {
      _startPinch();
      return;
    }
    final wasPinching = _pinching;
    _stopPinch();
    _pinching = false;
    if (_fingers.isEmpty) {
      final velocity = _dragging
          ? _velocity?.getVelocity().pixelsPerSecond
          : null;
      _stopPan();
      if (!canceled &&
          velocity != null &&
          velocity.distance >= kMinFlingVelocity) {
        _startFling(velocity);
      } else if (_gestureMoved) {
        _onSettled();
      }
      return;
    }
    // One finger left after a pinch keeps panning from where it is: no second
    // dead zone.
    if (wasPinching) {
      _panStart = _panLast = _fingers.values.first;
      _dragging = true;
      _velocity = VelocityTracker.withKind(PointerDeviceKind.touch);
    }
  }

  void _startPinch() {
    final camera = _mapController.camera;
    if (camera.size.width <= 0 || camera.size.height <= 0) return;
    final points = _fingers.values.toList();
    final line = points[1] - points[0];
    if (line.distance < 1) {
      _stopPinch();
      return;
    }
    final span = line.distance;
    final angle = math.atan2(line.dy, line.dx);
    _capturePinch(span, angle, (points[0] + points[1]) / 2);
    _pinchStarted = false;
    _pinchZooms = false;
    _pinchRotates = false;
  }

  void _stopPinch() {
    _pinchStartSpan = null;
    _pinchStartAngle = null;
    _pinchStartCentroid = null;
    _pinchAnchor = null;
    _pinchStarted = false;
    _pinchZooms = false;
    _pinchRotates = false;
  }

  void _capturePinch(double span, double angle, Offset centroid) {
    final camera = _mapController.camera;
    _pinchStartSpan = span;
    _pinchStartAngle = angle;
    _pinchStartZoom = camera.zoom;
    _pinchStartRotation = camera.rotation;
    _pinchStartCentroid = centroid;
    _pinchAnchor = camera.offsetToCrs(centroid);
    _pinchLastTurn = 0;
    _pinchTurnSteps = 0;
  }

  void _rebasePinch(
    double span,
    double angle,
    Offset centroid, {
    required bool zooms,
    required bool rotates,
  }) {
    _followLocation = false;
    _capturePinch(span, angle, centroid);
    _pinchStarted = true;
    _pinchZooms = zooms;
    _pinchRotates = rotates;
    // The pinch moves the camera through the controller, so it reports no
    // gesture; this is where a two-finger pan becomes a view the user chose.
    _cameraChosen = true;
    _gestureMoved = true;
  }

  void _updatePinch() {
    final startSpan = _pinchStartSpan;
    final startAngle = _pinchStartAngle;
    if (startSpan == null || startAngle == null) return;
    final points = _fingers.values.toList();
    final line = points[1] - points[0];
    final span = line.distance;
    if (span == 0) return;
    final angle = math.atan2(line.dy, line.dx);
    final centroid = (points[0] + points[1]) / 2;
    final turn = _angleDelta(angle - startAngle);
    final sameDirection =
        _pinchLastTurn == 0 || turn.sign == _pinchLastTurn.sign;
    _pinchTurnSteps = turn.abs() > _pinchLastTurn.abs() && sameDirection
        ? _pinchTurnSteps + 1
        : 0;
    _pinchLastTurn = turn;

    if (!_pinchStarted) {
      final turning =
          _pinchTurnSteps >= 2 &&
          turn.abs() * 180 / math.pi >= _pinchRotateStart - 1e-9;
      // A twist also nudges the span: hold a zoom or pan for one update so a
      // deliberate turn is not locked out by that nudge.
      final maybeTurning =
          !turning && _pinchTurnSteps >= 1 && turn.abs() * 180 / math.pi >= 2.0;
      final spanMoved = (span - startSpan).abs() >= _pinchSlop;
      final panMoved = (centroid - _pinchStartCentroid!).distance >= _pinchSlop;
      if (!turning && !maybeTurning && !spanMoved && !panMoved) return;
      if (maybeTurning) return;
      _rebasePinch(
        span,
        angle,
        centroid,
        zooms: spanMoved && !turning,
        rotates: turning,
      );
      if (turning) return;
    }

    var scale = span / _pinchStartSpan!;
    var turned = _angleDelta(angle - _pinchStartAngle!);

    if (!_pinchZooms && (span - _pinchStartSpan!).abs() >= _pinchSlop) {
      // A late zoom drops its own slop instead of applying it as a jump.
      _pinchStartSpan = span;
      _pinchZooms = true;
    }
    if (!_pinchRotates &&
        !_pinchZooms &&
        _pinchTurnSteps >= 2 &&
        turned.abs() * 180 / math.pi >= _pinchRotateStart - 1e-9) {
      // A late rotation drops its own slop instead of applying it as a jump.
      _pinchStartAngle = angle;
      _pinchLastTurn = 0;
      _pinchTurnSteps = 0;
      _pinchRotates = true;
    }
    scale = span / _pinchStartSpan!;
    turned = _angleDelta(angle - _pinchStartAngle!);

    final camera = _mapController.camera;
    final zoom = _pinchZooms
        ? camera.clampZoom(_pinchStartZoom! + math.log(scale) / math.ln2)
        : _pinchStartZoom!;
    final rotation =
        _pinchStartRotation! + (_pinchRotates ? turned * 180 / math.pi : 0);
    // Keep the point grabbed at the start under the fingers as they move.
    final fromCenter = centroid - camera.nonRotatedSize.center(Offset.zero);
    final center = camera.unprojectAtZoom(
      camera.projectAtZoom(_pinchAnchor!, zoom) -
          _rotate(fromCenter, rotation * math.pi / 180),
      zoom,
    );
    _mapController.moveAndRotate(center, zoom, rotation);
  }

  double _angleDelta(double radians) =>
      (radians + math.pi) % (2 * math.pi) - math.pi;

  Offset _rotate(Offset offset, double radians) {
    final cos = math.cos(radians);
    final sin = math.sin(radians);
    return Offset(
      cos * offset.dx + sin * offset.dy,
      cos * offset.dy - sin * offset.dx,
    );
  }

  /// Splits the caches into clusterable pins and the open card's pin, which
  /// stays out of the clusters so a bubble cannot hide it.
  ///
  /// Only caches in [_markerBox] become markers: a pin for every cache of the
  /// 3x search answer is too much work and memory on a phone.
  void _rebuildMarkers() {
    final selected = _selected?.cache;
    final box = _markerBox;
    final zoom = _markerZoom;
    final caches = zoom != null && zoom <= _clusterMaxZoom
        ? _store.allCaches()
        : (box == null ? const <Cache>[] : _store.cachesIn(box));
    _clusterMarkers = [
      for (final c in _filter.apply(caches))
        if (c.geocode != selected?.geocode && c.hasCoordinates)
          _markerFor(c, selected: false),
    ];
    _selectedMarker = selected == null || !selected.hasCoordinates
        ? null
        : _markerFor(selected, selected: true);
  }

  _CacheMarker _markerFor(Cache c, {required bool selected}) {
    String? status;
    if (c.userFound) {
      status = 'found';
    } else if (c.userDidNotFind) {
      status = 'did not find';
    }
    final label = [
      c.name,
      c.typeName,
      if (c.premiumOnly) 'premium',
      ?status,
    ].join(', ');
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
        // A gesture that moved the map is not a tap: a short drag from a pin
        // pans without opening its card.
        onTap: () {
          if (!_gestureMoved) _openPopup(c);
        },
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          // The shape is smaller than the tap box: bottom-anchor it so the
          // tip still points at the coordinate.
          child: Align(
            alignment: Alignment.bottomCenter,
            // Cached pixels: a camera move repositions the pin, it does not
            // repaint its shadow and glyph.
            child: RepaintBoundary(
              key: ValueKey('pin-raster-${c.geocode}'),
              child: CachePin(
                typeId: c.typeId,
                selected: selected,
                userFound: c.userFound,
                userDidNotFind: c.userDidNotFind,
                premiumOnly: c.premiumOnly,
              ),
            ),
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
    if (_showList) _setListMode(false, resume: false);
    // Only a location error means the position is what failed; a search error
    // is retried as a search, even with no fix on a stored view.
    final reloadPosition = _locationError != null;
    setState(() {
      _searchError = null;
      _errorDismissible = false;
      _autoRetryUsed = false;
      _locationError = null;
      _awaitingFirstPins = reloadPosition;
    });
    if (reloadPosition) {
      // Without a fix the position is what is missing: restart the stream.
      // The camera keeps its place until a fix arrives.
      _syncStream();
      return;
    }
    // With a fix, retry the search, not the position: the viewport the user
    // chose is still the one to look at.
    _onSettled();
  }

  void _openPopup(Cache cache) {
    final origin = _distanceOrigin();
    final meters = cache.hasCoordinates && origin != null
        ? Geolocator.distanceBetween(
            origin.lat,
            origin.lon,
            cache.lat,
            cache.lon,
          )
        : null;
    setState(() {
      _selected = (cache: cache, meters: meters);
      _cardExpanded = false;
      _coordinatePin = null;
      _rebuildMarkers();
    });
  }

  ({double lat, double lon})? _distanceOrigin() {
    final fix = _center;
    if (fix != null) return fix;
    try {
      final camera = _mapController.camera;
      if (camera.size.width <= 0) return null;
      return (lat: camera.center.latitude, lon: camera.center.longitude);
    } on Object {
      return null;
    }
  }

  void _setListMode(bool list, {bool resume = true}) {
    if (list == _showList) return;
    if (list) {
      _cancelSettleSearch();
      _listOrigin = _distanceOrigin();
      _listOriginUsedFix = _center != null;
      setState(() {
        _showList = true;
        _selected = null;
        _cardExpanded = false;
        _rebuildMarkers();
      });
    } else {
      setState(() {
        _showList = false;
        _listOrigin = null;
        _listOriginUsedFix = false;
      });
      if (resume) _onSettled();
    }
  }

  void _openFromList(Cache cache) {
    _setListMode(false, resume: false);
    if (cache.hasCoordinates) {
      _followLocation = false;
      _flyTo(LatLng(cache.lat, cache.lon), _zoom);
    }
    _openPopup(cache);
  }

  void _setFilter(CacheFilter filter) {
    setState(() {
      _filter = filter;
      final selected = _selected;
      if (selected != null && !filter.matches(selected.cache)) {
        _selected = null;
      }
      _rebuildMarkers();
    });
  }

  void _clearFilter() => _setFilter(const CacheFilter());

  Future<void> _openFilter() async {
    final result = await showCacheFilterSheet(context, current: _filter);
    if (result == null || !mounted) return;
    _setFilter(result);
  }

  void _onLogged(int typeId) {
    final selected = _selected;
    if (selected == null) return;
    final updated = selected.cache.afterLog(typeId);
    if (identical(updated, selected.cache)) return;
    _updateSelectedCache(updated, selected.meters);
  }

  void _onLogState(bool found, bool dnf) {
    final selected = _selected;
    if (selected == null) return;
    final updated = selected.cache.withLogState(found: found, dnf: dnf);
    _updateSelectedCache(updated, selected.meters);
  }

  void _updateSelectedCache(Cache updated, double? meters) {
    _store.updateCache(updated);
    setState(() {
      _caches = _store.allCaches();
      _selected = (cache: updated, meters: meters);
      _rebuildMarkers();
    });
  }

  void _closePopup() {
    if (_selected == null) return;
    setState(() {
      _selected = null;
      _cardExpanded = false;
      _rebuildMarkers();
    });
  }

  void _setCardExpanded(bool expanded) {
    if (_cardExpanded == expanded) return;
    setState(() => _cardExpanded = expanded);
  }

  /// Shows a cache chosen in the search or account tab.
  void _onFocusRequested() {
    final request = widget.focus?.value;
    if (request == null) {
      _closePopup();
      return;
    }
    if (_showList) _setListMode(false, resume: false);
    switch (request) {
      case CacheFocusRequest(:final cache):
        int rank(Cache item) =>
            (item.hasCoordinates ? 2 : 0) + (item.typeId != null ? 1 : 0);
        final index = _caches.indexWhere(
          (item) => item.geocode == cache.geocode,
        );
        final onMap = index < 0 ? null : _caches[index];
        final shown = onMap != null && rank(onMap) >= rank(cache)
            ? onMap
            : cache;
        if (!shown.hasCoordinates) {
          // A Premium cache on a basic account has no position: there is no
          // pin to add and nothing to fly to, so the card is the whole answer.
          _openPopup(shown);
          return;
        }
        if (index < 0) {
          _store.remember(shown);
        } else if (rank(cache) > rank(_caches[index])) {
          _store.updateCache(cache);
        }
        _caches = _store.allCaches();
        _followLocation = false;
        _flyTo(LatLng(shown.lat, shown.lon), _zoom);
        _openPopup(shown);
      case PlaceFocusRequest(:final lat, :final lon):
        if (_coordinatePin != null) {
          setState(() => _coordinatePin = null);
        }
        _closePopup();
        _followLocation = false;
        _flyTo(LatLng(lat, lon), _zoom);
      case CoordinateFocusRequest(:final lat, :final lon):
        _closePopup();
        _followLocation = false;
        setState(() => _coordinatePin = LatLng(lat, lon));
        _flyTo(LatLng(lat, lon), _coordinateZoom);
    }
  }

  void _centreOnCoordinate() {
    if (_coordinatePin == null) return;
    _followLocation = false;
    _flyTo(_coordinatePin!, _coordinateZoom);
  }

  /// Centres on the last fix. The stream keeps it current; a stopped stream
  /// is restarted.
  void _locate() {
    _followLocation = true;
    final known = _userPosition;
    if (known != null) _flyTo(LatLng(known.lat, known.lon), _zoom);
    if (_positionSub == null) _syncStream();
  }

  /// Flies the camera; the arrival is noticed in [_onCameraMoved], because a
  /// cancelled animation never completes its future.
  void _flyTo(LatLng dest, double zoom) {
    final camera = _mapController.camera;
    if (camera.size.width == 0) return;
    if (camera.center == dest && camera.zoom == zoom) {
      _onSettled();
      return;
    }
    _panning = true;
    _flyTarget = dest;
    unawaited(
      _animated.animateTo(
        dest: dest,
        zoom: zoom,
        duration: _panDuration,
        curve: Curves.easeOutCubic,
      ),
    );
  }

  /// The first frame: the stored view when there is one, else the fix once it
  /// lands, else the neutral placeholder.
  LatLng get _initialCenter {
    final view = widget.initialView;
    if (view != null) return LatLng(view.lat, view.lon);
    final center = _center;
    if (center != null) return LatLng(center.lat, center.lon);
    return const LatLng(0, 0);
  }

  @override
  Widget build(BuildContext context) {
    final rows = _showList
        ? cacheRowsByDistance(_filter.apply(_caches), _listOrigin)
        : const <({Cache cache, double? meters})>[];
    final listMotion = AppMotion.durationOf(context, AppMotion.standard);
    final controlFade = AppMotion.durationOf(context, AppMotion.quick);
    final hideMapControls = _cardExpanded && _selected != null;
    final showCoordinateCaption =
        !_showList && _selected == null && _coordinatePin != null;
    return PopScope(
      // Back closes the card first; with no card it leaves the map as before.
      canPop: _selected == null && !_showList,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_showList) {
          _setListMode(false);
          return;
        }
        _closePopup();
      },
      child: Scaffold(
        body: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _initialCenter,
                initialZoom: _zoom,
                onMapReady: _onMapReady,
                interactionOptions: _mapInteractions,
                onPositionChanged: _onCameraMoved,
                onMapEvent: _onMapEvent,
                onPointerDown: _onPointerDown,
                onPointerMove: _onPointerMove,
                onPointerUp: _onPointerUp,
                onPointerCancel: _onPointerCancel,
                onTap: (_, _) => _closePopup(),
              ),
              children: [
                widget.mapLayer ?? const VectorMapLayer(),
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
                  MarkerLayer(
                    key: const ValueKey('selected-pin-layer'),
                    markers: [_selectedMarker!],
                  ),
                if (_coordinatePin != null)
                  MarkerLayer(
                    key: const ValueKey('coordinate-pin-layer'),
                    markers: [
                      Marker(
                        point: _coordinatePin!,
                        width: CoordinatePin.tapSize,
                        height: CoordinatePin.tapSize,
                        alignment: Alignment.topCenter,
                        child: Semantics(
                          image: true,
                          label:
                              'Searched coordinate, '
                              '${formatCoordinates(_coordinatePin!.latitude, _coordinatePin!.longitude)}',
                          child: const Align(
                            alignment: Alignment.bottomCenter,
                            child: RepaintBoundary(
                              key: ValueKey('coordinate-pin'),
                              child: CoordinatePin(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (_userPosition != null)
                  MarkerLayer(
                    key: const ValueKey('user-dot-layer'),
                    markers: [
                      Marker(
                        point: LatLng(_userPosition!.lat, _userPosition!.lon),
                        width: 96,
                        height: 96,
                        child: ValueListenableBuilder<double?>(
                          valueListenable: _heading,
                          builder: (context, heading, _) =>
                              ValueListenableBuilder<double>(
                                valueListenable: _mapRotation,
                                builder: (context, rotation, _) => UserDot(
                                  locked: _hasCurrentFix,
                                  heading: heading,
                                  mapRotation: rotation,
                                ),
                              ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            // Under the list, so it reveals the map and its chrome together.
            Positioned.fill(
              child: IgnorePointer(
                ignoring: _showList,
                child: Stack(
                  children: [
                    // Under the cards, so pins stay readable while the next view loads.
                    // The credit returns with the map: it carries the licence notice.
                    if (!_showList)
                      Positioned(
                        left: 0,
                        bottom: 0,
                        child: SafeArea(
                          minimum: const EdgeInsets.only(left: 12, bottom: 12),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              MapCredit(
                                mapBrightness: Theme.of(context).brightness,
                                onTap: () => showMapCredit(context),
                              ),
                              // Sits inside the credit's touch box, so it absorbs its taps.
                              if ((_searching || _awaitingFirstPins) &&
                                  _locationError == null &&
                                  _searchError == null)
                                Positioned(
                                  left: 28,
                                  top: 9,
                                  child: AbsorbPointer(
                                    child: LoadingPill(
                                      compact: showCoordinateCaption,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    // Under the card and the error card, like the filter.
                    if (!_showList)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: SafeArea(
                          minimum: const EdgeInsets.only(right: 12, bottom: 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              MapCompass(controller: _mapController),
                              const SizedBox(height: 8),
                              LocateButton(onPressed: _locate),
                            ],
                          ),
                        ),
                      ),
                    if (!_showList && _showRateLimitBanner)
                      Positioned(
                        top: 0,
                        left: 0,
                        child: SafeArea(
                          minimum: const EdgeInsets.only(top: 12, left: 12),
                          child: RateLimitBanner(
                            key: ValueKey(_rateLimitEpisode),
                            onTap: _showRateLimitDialog,
                          ),
                        ),
                      ),
                    if (showCoordinateCaption)
                      Positioned(
                        left: 72,
                        right: 72,
                        bottom: 0,
                        child: SafeArea(
                          minimum: const EdgeInsets.only(bottom: 12),
                          child: SizedBox(
                            height: 48,
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Semantics(
                                  button: true,
                                  label:
                                      'Centre on searched coordinate, '
                                      '${formatCoordinates(_coordinatePin!.latitude, _coordinatePin!.longitude)}',
                                  onTap: _centreOnCoordinate,
                                  excludeSemantics: true,
                                  child: Material(
                                    key: const ValueKey('coordinate-caption'),
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surface,
                                    shape: StadiumBorder(
                                      side: BorderSide(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .outlineVariant,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      customBorder: const StadiumBorder(),
                                      onTap: _centreOnCoordinate,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              PhosphorIconsRegular.crosshair,
                                              size: 16,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              formatCoordinates(
                                                _coordinatePin!.latitude,
                                                _coordinatePin!.longitude,
                                              ),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall,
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
                      ),
                  ],
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: listMotion,
                switchInCurve: AppMotion.ease,
                switchOutCurve: AppMotion.ease,
                transitionBuilder: (child, animation) => IgnorePointer(
                  ignoring: animation.status == AnimationStatus.reverse,
                  child: FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 0.04),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                ),
                child: _showList
                    ? MapCacheList(
                        key: const ValueKey('map-cache-list'),
                        rows: rows,
                        loading: _searching || _awaitingFirstPins,
                        filterActive: !_filter.isDefault && _caches.isNotEmpty,
                        onClearFilter: _clearFilter,
                        onCacheTap: _openFromList,
                      )
                    : const SizedBox.shrink(key: ValueKey('map-no-list')),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: SafeArea(
                minimum: const EdgeInsets.only(top: 12, right: 12),
                child: IgnorePointer(
                  ignoring: hideMapControls,
                  child: ExcludeSemantics(
                    excluding: hideMapControls,
                    child: AnimatedOpacity(
                      key: const ValueKey('map-filter-fade'),
                      opacity: hideMapControls ? 0 : 1,
                      duration: controlFade,
                      curve: AppMotion.ease,
                      child: MapFilterButton(
                        activeCount: _filter.activeCount,
                        onPressed: () => unawaited(_openFilter()),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                minimum: const EdgeInsets.only(top: 12),
                child: Center(
                  child: IgnorePointer(
                    ignoring: hideMapControls,
                    child: ExcludeSemantics(
                      excluding: hideMapControls,
                      child: AnimatedOpacity(
                        key: const ValueKey('map-switch-fade'),
                        opacity: hideMapControls ? 0 : 1,
                        duration: controlFade,
                        curve: AppMotion.ease,
                        child: MapModeSwitch(
                          list: _showList,
                          onChanged: _setListMode,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!_showList && _selected != null)
              Positioned.fill(
                child: PinPopup(
                  key: ValueKey('popup-${_selected!.cache.geocode}'),
                  cache: _selected!.cache,
                  distanceMeters: _selected!.meters,
                  onClose: _closePopup,
                  loader: widget.client,
                  onSessionExpired: widget.onSessionExpired,
                  onLogged: _onLogged,
                  onLogState: _onLogState,
                  onExpandedChanged: _setCardExpanded,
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
                  child: ErrorRetryRow(
                    // The position error comes first: without a fix the map
                    // cannot centre on the user at all.
                    message: _locationError ?? _searchError!,
                    onRetry: _retry,
                    onDismiss: _errorDismissible && _locationError == null
                        ? _dismissSearchError
                        : null,
                    dismissKey: const ValueKey('dismiss-search-error'),
                    padding: const EdgeInsets.all(12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
