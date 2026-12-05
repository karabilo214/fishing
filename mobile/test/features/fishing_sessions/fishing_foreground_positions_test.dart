import 'dart:async';

import 'package:fishtactix/features/fishing_session/data/fishing_foreground_positions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class FakeFishingGeolocator extends GeolocatorPlatform {
  bool serviceEnabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationAccuracyStatus accuracyStatus = LocationAccuracyStatus.precise;
  final positions = StreamController<Position>.broadcast();
  int permissionRequests = 0;
  int currentRequests = 0;
  int lastKnownRequests = 0;
  int streamRequests = 0;
  LocationSettings? settings;
  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracyStatus;
  @override
  Future<LocationPermission> requestPermission() async {
    permissionRequests++;
    return permission;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    currentRequests++;
    throw StateError('Current position fallback is forbidden');
  }

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    lastKnownRequests++;
    return null;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    settings = locationSettings;
    streamRequests++;
    return positions.stream;
  }
}

void main() => fishingForegroundPositionsTests();

void fishingForegroundPositionsTests() {
  late FakeFishingGeolocator platform;
  late GeolocatorFishingPositions source;
  final now = DateTime.utc(2026, 12, 3, 12);
  setUp(() {
    platform = FakeFishingGeolocator();
    source = GeolocatorFishingPositions(
      platform: platform,
      clock: () => now,
      targetPlatform: TargetPlatform.android,
    );
  });
  tearDown(() async => await platform.positions.close());
  test(
    'denied permission and disabled services never prompt or subscribe',
    () async {
      platform.permission = LocationPermission.denied;
      expect(await source.access(), LocationAccess.denied);
      await expectLater(
        source.watch().first,
        throwsA(isA<FishingPositionUnavailable>()),
      );
      platform.serviceEnabled = false;
      expect(await source.access(), LocationAccess.serviceDisabled);
      expect(platform.permissionRequests, 0);
      expect(platform.streamRequests, 0);
      expect(platform.lastKnownRequests, 0);
      expect(platform.currentRequests, 0);
    },
  );
  test(
    'fresh stream keeps raw RAM coordinates, accuracy and source time',
    () async {
      final received = <AutoFishingFix>[];
      final subscription = source.watch().listen(received.add);
      while (!platform.positions.hasListener) {
        await Future<void>.delayed(Duration.zero);
      }
      final observed = now.subtract(const Duration(seconds: 1));
      platform.positions.add(
        Position(
          latitude: 50.123456789,
          longitude: 20.987654321,
          timestamp: observed,
          accuracy: 731.5,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        ),
      );
      while (received.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(received.single.latitude, 50.123456789);
      expect(received.single.longitude, 20.987654321);
      expect(received.single.accuracyM, 731.5);
      expect(received.single.observedAt, observed);
      expect(received.single.receivedAt, now);
      final settings = platform.settings! as AndroidSettings;
      expect(settings.accuracy, LocationAccuracy.high);
      expect(settings.maxUpdateAge, Duration.zero);
      expect(settings.intervalDuration, isNull);
      expect(settings.timeLimit, isNull);
      expect(settings.foregroundNotificationConfig, isNull);
      expect(platform.permissionRequests, 0);
      expect(platform.currentRequests, 0);
      expect(platform.lastKnownRequests, 0);
      await subscription.cancel();
      expect(platform.positions.hasListener, isFalse);
    },
  );

  for (final accuracy in [
    LocationAccuracyStatus.reduced,
    LocationAccuracyStatus.unknown,
  ]) {
    test(
      'foreground stream respects the granted accuracy: $accuracy',
      () async {
        platform.accuracyStatus = accuracy;
        final subscription = source.watch().listen((_) {});
        while (!platform.positions.hasListener) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(platform.settings?.accuracy, LocationAccuracy.low);
        expect(platform.permissionRequests, 0);
        expect(platform.lastKnownRequests, 0);
        await subscription.cancel();
        expect(platform.positions.hasListener, isFalse);
      },
    );
  }
  test(
    'an absent native accuracy stays unknown rather than becoming perfect',
    () async {
      final first = source.watch().first;
      while (!platform.positions.hasListener) {
        await Future<void>.delayed(Duration.zero);
      }
      platform.positions.add(
        Position.fromMap({
          'latitude': 50.0,
          'longitude': 20.0,
          'timestamp': now.millisecondsSinceEpoch,
        }),
      );
      final fix = await first;
      expect(fix.accuracyM, 0);
      expect(fix.valid, isFalse);
      expect(platform.positions.hasListener, isFalse);
    },
  );
  test(
    'mock-location provenance reaches the engine as an invalid observation',
    () async {
      final received = <AutoFishingFix>[];
      final subscription = source.watch().listen(received.add);
      while (!platform.positions.hasListener) {
        await Future<void>.delayed(Duration.zero);
      }
      platform.positions.add(
        Position(
          latitude: 50,
          longitude: 20,
          timestamp: now,
          accuracy: 1,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
          isMocked: true,
        ),
      );
      while (received.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(received.single.isMocked, isTrue);
      expect(received.single.valid, isFalse);
      await subscription.cancel();
      expect(platform.positions.hasListener, isFalse);
    },
  );
  test(
    'a permission revocation between checks cannot request an upgrade',
    () async {
      expect(await source.access(), LocationAccess.granted);
      platform.permission = LocationPermission.deniedForever;
      await expectLater(
        source.watch().first,
        throwsA(isA<FishingPositionUnavailable>()),
      );
      expect(platform.permissionRequests, 0);
      expect(platform.streamRequests, 0);
    },
  );
}
