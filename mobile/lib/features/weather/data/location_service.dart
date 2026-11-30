import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

/// Whether the app may read the device's approximate position.
enum LocationAccess { granted, denied, deniedForever, serviceDisabled }

/// Approximate position for local facts (weather, moon). Only coarse
/// location is requested, and the result is rounded to [GridPoint] at once.
abstract interface class LocationService {
  Future<LocationAccess> access();

  /// Shows the system permission dialog when it is still allowed to.
  Future<LocationAccess> request();

  /// Null when the position cannot be determined right now.
  Future<GridPoint?> current();

  Future<void> openSettings();
}

class GeolocatorLocationService implements LocationService {
  const new();

  @override
  Future<LocationAccess> access() async =>
      _map(await Geolocator.checkPermission());

  @override
  Future<LocationAccess> request() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationAccess.serviceDisabled;
    }
    return _map(await Geolocator.requestPermission());
  }

  @override
  Future<GridPoint?> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return null;
    }
    Position? position;
    try {
      // With approximate permission Android serves Wi-Fi/cell positions
      // (higher priorities are downgraded), which is enough for the grid.
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } on Exception {
      position = await Geolocator.getLastKnownPosition();
    }
    return position == null
        ? null
        : GridPoint.rounded(position.latitude, position.longitude);
  }

  @override
  Future<void> openSettings() => Geolocator.openAppSettings();

  static LocationAccess _map(LocationPermission permission) =>
      switch (permission) {
        LocationPermission.always ||
        LocationPermission.whileInUse => LocationAccess.granted,
        LocationPermission.deniedForever => LocationAccess.deniedForever,
        LocationPermission.denied ||
        LocationPermission.unableToDetermine => LocationAccess.denied,
      };
}

final locationServiceProvider = Provider<LocationService>(
  (ref) => const GeolocatorLocationService(),
);
