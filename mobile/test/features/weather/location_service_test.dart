import 'package:fishtactix/features/weather/data/location_service.dart';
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

void main() {
  test('unavailable current and cached positions return no data', () async {
    final original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _UnavailableLocation();
    addTearDown(() => GeolocatorPlatform.instance = original);
    expect(await const GeolocatorLocationService().current(), isNull);
  });
}
