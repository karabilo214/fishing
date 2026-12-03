import 'dart:async';

import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

/// Fresh sensor observations stay in RAM and never become cached fixes.
abstract interface class FishingForegroundPositions {
  Future<LocationAccess> access();
  Stream<AutoFishingFix> watch();
}

class GeolocatorFishingPositions implements FishingForegroundPositions {
  new({
    GeolocatorPlatform? platform,
    DateTime Function()? clock,
    TargetPlatform? targetPlatform,
  }) : platform = platform ?? GeolocatorPlatform.instance,
       clock = clock ?? DateTime.now,
       targetPlatform = targetPlatform ?? defaultTargetPlatform;
  final GeolocatorPlatform platform;
  final DateTime Function() clock;
  final TargetPlatform targetPlatform;

  @override
  Future<LocationAccess> access() async {
    if (!await platform.isLocationServiceEnabled()) {
      return LocationAccess.serviceDisabled;
    }
    return switch (await platform.checkPermission()) {
      LocationPermission.always ||
      LocationPermission.whileInUse => LocationAccess.granted,
      LocationPermission.deniedForever => LocationAccess.deniedForever,
      _ => LocationAccess.denied,
    };
  }

  @override
  Stream<AutoFishingFix> watch() => Stream.multi((output) {
    StreamSubscription<Position>? subscription;
    var cancelled = false;
    output.onCancel = () async {
      // Native observation is cancelled directly, without awaiting another fix.
      cancelled = true;
      await subscription?.cancel();
    };
    Future<void> subscribe() async {
      try {
        // No permission request, last-known fallback or foreground service.
        final permission = await access();
        if (cancelled) return;
        if (permission != LocationAccess.granted) {
          throw const FishingPositionUnavailable();
        }
        final settings = targetPlatform == TargetPlatform.android
            ? AndroidSettings(
                accuracy: LocationAccuracy.low,
                maxUpdateAge: Duration.zero,
              )
            : const LocationSettings(accuracy: LocationAccuracy.low);
        subscription = platform
            .getPositionStream(locationSettings: settings)
            .listen(
              (position) {
                if (cancelled) return;
                output.add(
                  AutoFishingFix(
                    latitude: position.latitude,
                    longitude: position.longitude,
                    accuracyM: position.accuracy,
                    observedAt: position.timestamp.toUtc(),
                    receivedAt: clock().toUtc(),
                    isMocked: position.isMocked,
                  ),
                );
              },
              onError: (Object error, StackTrace stack) {
                if (!cancelled) output.addError(error, stack);
              },
              onDone: () {
                if (!cancelled) unawaited(output.close());
              },
            );
        if (cancelled) await subscription?.cancel();
      } on Object catch (error, stack) {
        if (!cancelled) {
          await (output..addError(error, stack)).close();
        }
      }
    }

    unawaited(subscribe());
  });
}

class FishingPositionUnavailable implements Exception {
  const new();
  @override
  String toString() => 'Fresh fishing position unavailable.';
}

final fishingForegroundPositionsProvider = Provider<FishingForegroundPositions>(
  (ref) => GeolocatorFishingPositions(),
);
