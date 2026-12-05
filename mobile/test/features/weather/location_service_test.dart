import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class _UnavailableLocation extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    throw PlatformException(code: 'ERROR_WHILE_ACQUIRING_POSITION');
  }

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    throw PlatformException(code: 'ERROR_WHILE_ACQUIRING_POSITION');
  }
}

class _SystemCachedLocation extends _UnavailableLocation {
  new({this.primaryThrows = false});
  final bool primaryThrows;
  final requests = <bool>[];

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    requests.add(forceLocationManager);
    if (!forceLocationManager) {
      if (primaryThrows) throw PlatformException(code: 'UNAVAILABLE');
      return null;
    }
    return Position(
      latitude: 12.3456,
      longitude: 23.4567,
      timestamp: DateTime.utc(2026, 12, 5),
      accuracy: 100,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

void main() {
  test('unavailable current and cached positions return no data', () async {
    final original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _UnavailableLocation();
    addTearDown(() => GeolocatorPlatform.instance = original);
    expect(await const GeolocatorLocationService().current(), isNull);
  });
  for (final primaryThrows in [false, true]) {
    test('Android system cache survives missing Play Services fix '
        '(primary throws: $primaryThrows)', () async {
      final original = GeolocatorPlatform.instance;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final platform = _SystemCachedLocation(primaryThrows: primaryThrows);
      GeolocatorPlatform.instance = platform;
      addTearDown(() {
        GeolocatorPlatform.instance = original;
        debugDefaultTargetPlatformOverride = null;
      });
      expect(
        await const GeolocatorLocationService().current(),
        const GridPoint(12.35, 23.46),
      );
      expect(platform.requests, [false, true]);
    });
  }
}
