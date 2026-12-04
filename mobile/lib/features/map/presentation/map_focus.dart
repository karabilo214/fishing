import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A point inside a waterbody the bite forecast tab should open, set by the
/// home screen before switching to the tab.
class MapFocus {
  const new(this.latitude, this.longitude, {this.waterbody});

  final double latitude;
  final double longitude;
  final WaterbodySummary? waterbody;
}

class MapFocusController extends Notifier<MapFocus?> {
  @override
  MapFocus? build() => null;

  // A setter (lint): the request simply replaces the previous one.
  // ignore: avoid_setters_without_getters
  set request(MapFocus target) => state = target;

  /// The map took the request; a later visit to the tab starts as usual.
  MapFocus? take() {
    final target = state;
    state = null;
    return target;
  }
}

final mapFocusProvider = NotifierProvider<MapFocusController, MapFocus?>(
  MapFocusController.new,
);
