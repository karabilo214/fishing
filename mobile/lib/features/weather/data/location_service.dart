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

  /// The app's permission settings.
  Future<void> openSettings();

  /// The phone's location switch.
  Future<void> openLocationSettings();
}

class GeolocatorLocationService implements LocationService {
  const new();

  @override
  Future<LocationAccess> access() async {
    final permission = _map(await Geolocator.checkPermission());
    // Without the location switch no permission helps; it comes first.
    if (permission != LocationAccess.deniedForever &&
        !await Geolocator.isLocationServiceEnabled()) {
      return LocationAccess.serviceDisabled;
    }
    return permission;
  }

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
      try {
        position = await Geolocator.getLastKnownPosition();
      } on Exception {
        // A fresh device can have neither a fix nor a working cached provider.
        return null;
      }
    }
    return position == null
        ? null
        : GridPoint.rounded(position.latitude, position.longitude);
  }

  @override
  Future<void> openSettings() => Geolocator.openAppSettings();

  @override
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();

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
