import 'dart:async';

import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/home/data/suggestions_repository.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/data/weather_repository.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What happened with the last attempt to update local facts. The facts
/// themselves come from the local copy ([weatherFactsProvider]).
class WeatherStatus {
  const new({
    this.access,
    this.refreshing = false,
    this.failure,
    this.positionUnavailable = false,
  });

  /// Null until checked.
  final LocationAccess? access;
  final bool refreshing;

  /// The last update failed (e.g. no network); the old copy is still shown.
  final AppFailure? failure;
  final bool positionUnavailable;
}

/// Updates weather and the nearby waterbodies only while the home or weather
/// screen is in use: on open, on
/// return to the app and on pull-to-refresh. Nothing runs in the background.
class WeatherController extends Notifier<WeatherStatus> {
  @override
  WeatherStatus build() => const WeatherStatus();

  LocationService get _location => ref.read(locationServiceProvider);

  /// Checks the permission without asking and updates if it is granted.
  Future<void> start() async {
    final access = await _location.access();
    state = WeatherStatus(access: access);
    if (access == LocationAccess.granted) {
      await refresh();
    }
  }

  /// Asks for the permission (an explicit tap by the user).
  Future<void> allow() async {
    final access = switch (state.access) {
      LocationAccess.deniedForever => await _settings(_location.openSettings),
      LocationAccess.serviceDisabled => await _settings(
        _location.openLocationSettings,
      ),
      _ => await _location.request(),
    };
    state = WeatherStatus(access: access);
    if (access == LocationAccess.granted) {
      await refresh();
    }
  }

  /// On return to the app: the user may have changed the location settings.
  Future<void> resume() => start();

  Future<LocationAccess> _settings(Future<void> Function() open) async {
    await open();
    return await _location.access();
  }

  Future<void> refresh({bool force = false}) async {
    if (state.refreshing || state.access != LocationAccess.granted) {
      return;
    }
    state = WeatherStatus(access: state.access, refreshing: true);
    final point = await _location.current();
    if (point == null) {
      // The location switch may have been turned off meanwhile.
      final access = await _location.access();
      state = WeatherStatus(
        access: access,
        positionUnavailable: access == LocationAccess.granted,
      );
      return;
    }
    AppFailure? failed;
    try {
      await ref.read(weatherRepositoryProvider).refresh(point, force: force);
    } on AppFailure catch (failure) {
      failed = failure;
    }
    // The home screen's waterbodies are tied to the same approximate point.
    try {
      await ref
          .read(suggestionsRepositoryProvider)
          .refresh(point, force: force);
    } on AppFailure catch (failure) {
      failed ??= failure;
    }
    state = WeatherStatus(access: state.access, failure: failed);
  }
}

final weatherControllerProvider =
    NotifierProvider<WeatherController, WeatherStatus>(WeatherController.new);

final weatherFactsProvider = StreamProvider<WeatherFacts?>(
  (ref) => ref.watch(weatherRepositoryProvider).watch(),
);
