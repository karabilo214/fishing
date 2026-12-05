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
  new({this.primaryThrows = false, this.live, this.primary, this.system});
  final bool primaryThrows;
  final Position? live;
  final Position? primary;
  final Position? system;
  final requests = <bool>[];

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async =>
      live ??
      await super.getCurrentPosition(locationSettings: locationSettings);

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    requests.add(forceLocationManager);
    if (!forceLocationManager) {
      if (primaryThrows) throw PlatformException(code: 'UNAVAILABLE');
      return primary;
    }
    return system;
  }
}

Position _cached(DateTime timestamp, {double latitude = 12.3456}) => Position(
  latitude: latitude,
  longitude: 23.4567,
  timestamp: timestamp,
  accuracy: 100,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  final now = DateTime.utc(2026, 12, 5, 12);
  void useAndroid(_SystemCachedLocation platform) {
    final original = GeolocatorPlatform.instance;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    GeolocatorPlatform.instance = platform;
    addTearDown(() {
      GeolocatorPlatform.instance = original;
      debugDefaultTargetPlatformOverride = null;
    });
  }

  test(
    'old Play Services fix does not hide a fresh Android system fix',
    () async {
      final platform = _SystemCachedLocation(
        primary: _cached(now.subtract(const Duration(hours: 1)), latitude: 40),
        system: _cached(now.subtract(const Duration(seconds: 30))),
      );
      useAndroid(platform);
      expect(
        await GeolocatorLocationService(clock: () => now).current(),
        const GridPoint(12.35, 23.46),
      );
      expect(platform.requests, [false, true]);
    },
  );

  test('both expired and future-dated fixes are ignored', () async {
    final platform = _SystemCachedLocation(
      live: _cached(now.subtract(const Duration(hours: 1))),
      primary: _cached(now.add(const Duration(seconds: 1))),
      system: _cached(now.subtract(const Duration(minutes: 5, seconds: 1))),
    );
    useAndroid(platform);
    expect(await GeolocatorLocationService(clock: () => now).current(), isNull);
    expect(platform.requests, [false, true]);
  });

  test('a recent cache is still returned as a rounded grid point', () async {
    final platform = _SystemCachedLocation(
      live: _cached(now, latitude: double.nan),
      primary: _cached(now.subtract(const Duration(minutes: 5))),
    );
    useAndroid(platform);
    expect(
      await GeolocatorLocationService(clock: () => now).current(),
      const GridPoint(12.35, 23.46),
    );
    expect(platform.requests, [false]);
  });

  test('valid live position bypasses both caches and is rounded', () async {
    final platform = _SystemCachedLocation(live: _cached(now));
    useAndroid(platform);
    expect(
      await GeolocatorLocationService(clock: () => now).current(),
      const GridPoint(12.35, 23.46),
    );
    expect(platform.requests, isEmpty);
  });

  test('unavailable current and cached positions return no data', () async {
    final original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _UnavailableLocation();
    addTearDown(() => GeolocatorPlatform.instance = original);
    expect(await const GeolocatorLocationService().current(), isNull);
  });
  for (final primaryThrows in [false, true]) {
    test('Android system cache survives missing Play Services fix '
        '(primary throws: $primaryThrows)', () async {
      final platform = _SystemCachedLocation(
        primaryThrows: primaryThrows,
        system: _cached(now.subtract(const Duration(seconds: 30))),
      );
      useAndroid(platform);
      expect(
        await GeolocatorLocationService(clock: () => now).current(),
        const GridPoint(12.35, 23.46),
      );
      expect(platform.requests, [false, true]);
    });
  }
}
