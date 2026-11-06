import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// A geolocator platform for tests: the permission it reports, the position
/// it returns and the failure it throws are all settable.
class FakeGeolocator extends GeolocatorPlatform {
  FakeGeolocator({
    this.permission = LocationPermission.whileInUse,
    this.permissionOnRequest,
    this.position,
    this.positionError,
  });

  /// The permission [checkPermission] reports.
  LocationPermission permission;

  /// The permission [requestPermission] grants; defaults to [permission].
  LocationPermission? permissionOnRequest;

  /// The position the lookup returns; without one the lookup times out.
  Position? position;

  /// What the position lookup throws instead of returning a position.
  Object? positionError;

  int checkPermissionCalls = 0;
  int requestPermissionCalls = 0;

  @override
  Future<LocationPermission> checkPermission() async {
    checkPermissionCalls++;
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requestPermissionCalls++;
    return permissionOnRequest ?? permission;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    if (positionError != null) throw positionError!;
    if (position != null) return position!;
    throw TimeoutException('no fix');
  }
}

/// A position at the given coordinates, for tests that need a fix.
Position fakePosition(double lat, double lon) => Position(
  latitude: lat,
  longitude: lon,
  timestamp: DateTime.fromMillisecondsSinceEpoch(0),
  accuracy: 1,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);
