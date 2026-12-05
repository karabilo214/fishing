import 'dart:math' as math;

import 'package:meta/meta.dart';

const _metersPerRadian = 6371008.8;
const double _radians = math.pi / 180;

typedef DepthTileBounds = ({
  double west,
  double south,
  double east,
  double north,
});

/// The position is used locally. Only [waterbodyId] and [tileKeys] go to API.
@immutable
class DepthArea {
  const new _(this.waterbodyId, this.latitude, this.longitude, this.tileKeys);

  static const double radiusM = 500;

  static DepthArea? around(
    String waterbodyId,
    double latitude,
    double longitude,
  ) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return null;
    }
    const angular = radiusM / _metersPerRadian;
    final south = (latitude - angular / _radians).clamp(-90.0, 90.0);
    final north = (latitude + angular / _radians).clamp(-90.0, 90.0);
    final deltaLon = south == -90 || north == 90
        ? 180.0
        : math.asin(math.sin(angular) / math.cos(latitude * _radians)) /
              _radians;
    final keys = <String>[];
    for (var row = _row(south); row <= _row(north); row++) {
      final count = _columns(row);
      final width = 360 / count;
      final low = ((longitude - deltaLon + 180) / width).floor();
      final high = ((longitude + deltaLon + 180) / width).floor();
      final columns = {for (var i = low; i <= high; i++) i % count}.toList()
        ..sort();
      for (final col in columns) {
        keys.add('$row.$col');
      }
    }
    return DepthArea._(
      waterbodyId,
      latitude,
      longitude,
      List.unmodifiable(keys),
    );
  }

  final String waterbodyId;
  final double latitude;
  final double longitude;
  final List<String> tileKeys;

  String get requestKey => '$waterbodyId/${tileKeys.join(',')}';

  bool contains(double lat, double lon) {
    final phi = (lat - latitude) * _radians;
    final lambda = ((lon - longitude + 540) % 360 - 180) * _radians;
    final sinLat = math.sin(phi / 2);
    final sinLon = math.sin(lambda / 2);
    final h =
        sinLat * sinLat +
        math.cos(latitude * _radians) *
            math.cos(lat * _radians) *
            sinLon *
            sinLon;
    final radius = math.sin(radiusM / (2 * _metersPerRadian));
    return h <= radius * radius;
  }

  static DepthTileBounds bounds(String key) {
    final parts = key.split('.');
    final row = int.parse(parts[0]);
    final col = int.parse(parts[1]);
    final width = 360 / _columns(row);
    return (
      west: col * width - 180,
      south: row / 100 - 90,
      east: (col + 1) * width - 180,
      north: (row + 1) / 100 - 90,
    );
  }

  static int _row(double latitude) =>
      ((latitude + 90) * 100).floor().clamp(0, 17999);
  static int _columns(int row) => math.max(
    1,
    (36000 * math.cos(((row + .5) / 100 - 90) * _radians)).round(),
  );
}
