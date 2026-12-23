import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:profitnet/core/location/location_service.dart';
import 'package:profitnet/core/model/geo_point.dart';

/// [GeolocatorPlatform] with scripted answers; records what was asked.
final class _FakeGeolocator extends GeolocatorPlatform {
  _FakeGeolocator({
    required this.permission,
    this.afterRequest,
    this.serviceEnabled = true,
    this.position,
    this.positionError,
    this.checkError,
  });

  LocationPermission permission;

  /// What the permission dialog answers; `null` keeps [permission].
  final LocationPermission? afterRequest;
  final bool serviceEnabled;
  final Position? position;
  final Object? positionError;
  final Object? checkError;

  int requests = 0;
  int positionCalls = 0;
  LocationSettings? settings;

  @override
  Future<LocationPermission> checkPermission() async {
    if (checkError != null) {
      Error.throwWithStackTrace(checkError!, StackTrace.current);
    }
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    return permission = afterRequest ?? permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    positionCalls++;
    settings = locationSettings;
    if (positionError != null) {
      Error.throwWithStackTrace(positionError!, StackTrace.current);
    }
    return position!;
  }

  @override
  Future<bool> openAppSettings() async => throw Exception('no settings app');
}

Position _position(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime.utc(2026, 12),
  accuracy: 1000,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

/// The mapping from plugin answers to [LocationResult] (spec 7.7, F-14).
void main() {
  Future<LocationResult> locate(_FakeGeolocator geolocator) =>
      GeolocatorLocationService(geolocator).currentLocation();

  test('granted, services on: the position, at low accuracy', () async {
    final _FakeGeolocator geolocator = _FakeGeolocator(
      permission: LocationPermission.whileInUse,
      position: _position(44.4267674, 26.1025384),
    );

    final LocationResult result = await locate(geolocator);

    expect(result, isA<LocationFound>());
    expect(
      (result as LocationFound).point,
      const GeoPoint(lat: 44.4267674, lng: 26.1025384),
    );
    expect(geolocator.requests, 0);
    expect(geolocator.settings?.accuracy, LocationAccuracy.low);
    expect(geolocator.settings?.timeLimit, isNotNull);
  });

  test('not decided yet: asks once, then uses the answer', () async {
    final _FakeGeolocator geolocator = _FakeGeolocator(
      permission: LocationPermission.denied,
      afterRequest: LocationPermission.always,
      position: _position(46.77, 23.6),
    );

    expect(await locate(geolocator), isA<LocationFound>());
    expect(geolocator.requests, 1);
  });

  test('declined in the dialog: denied (can be asked again)', () async {
    final _FakeGeolocator geolocator = _FakeGeolocator(
      permission: LocationPermission.denied,
    );

    expect(await locate(geolocator), isA<LocationPermissionDenied>());
    expect(geolocator.requests, 1);
    expect(geolocator.positionCalls, 0);
  });

  test('declined for good in the dialog: denied forever', () async {
    final _FakeGeolocator geolocator = _FakeGeolocator(
      permission: LocationPermission.denied,
      afterRequest: LocationPermission.deniedForever,
    );

    expect(await locate(geolocator), isA<LocationPermissionDeniedForever>());
  });

  test('already denied for good: no dialog, denied forever', () async {
    final _FakeGeolocator geolocator = _FakeGeolocator(
      permission: LocationPermission.deniedForever,
    );

    expect(await locate(geolocator), isA<LocationPermissionDeniedForever>());
    expect(geolocator.requests, 0);
    expect(geolocator.positionCalls, 0);
  });

  test('permission fine but location services off: unavailable', () async {
    final _FakeGeolocator geolocator = _FakeGeolocator(
      permission: LocationPermission.whileInUse,
      serviceEnabled: false,
    );

    expect(await locate(geolocator), isA<LocationUnavailable>());
    expect(geolocator.positionCalls, 0);
  });

  test('no fix in time, services switched off meanwhile or a plugin error: '
      'unavailable, never an exception', () async {
    for (final Object error in <Object>[
      TimeoutException('no fix'),
      const LocationServiceDisabledException(),
      _OtherPluginError(),
    ]) {
      expect(
        await locate(
          _FakeGeolocator(
            permission: LocationPermission.whileInUse,
            positionError: error,
          ),
        ),
        isA<LocationUnavailable>(),
        reason: '$error',
      );
    }
  });

  test('a permission error from the plugin: denied', () async {
    expect(
      await locate(
        _FakeGeolocator(
          permission: LocationPermission.whileInUse,
          checkError: const PermissionDeniedException('denied'),
        ),
      ),
      isA<LocationPermissionDenied>(),
    );
  });

  test('settings that cannot be opened report false', () async {
    expect(
      await GeolocatorLocationService(
        _FakeGeolocator(permission: LocationPermission.deniedForever),
      ).openAppSettings(),
      isFalse,
    );
  });
}

/// Stands for any other plugin failure.
final class _OtherPluginError implements Exception {}
