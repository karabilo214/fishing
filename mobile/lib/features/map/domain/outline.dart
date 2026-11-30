import 'dart:math' as math;

/// A waterbody shoreline (GeoJSON Polygon or MultiPolygon) for finding a
/// saved waterbody under a tapped point without a network.
class Outline {
  const new _(this._polygons, this.bounds);

  /// Throws [FormatException] for anything but a Polygon or MultiPolygon.
  factory fromGeoJson(Map<String, Object?> geometry) {
    final coordinates = geometry['coordinates'];
    if (coordinates is! List<Object?>) {
      throw const FormatException('GeoJSON coordinates expected');
    }
    final polygons = switch (geometry['type']) {
      'Polygon' => [_polygon(coordinates)],
      'MultiPolygon' => [
        for (final p in coordinates) _polygon(p! as List<Object?>),
      ],
      _ => throw const FormatException('Polygon or MultiPolygon expected'),
    };
    var minLat = double.infinity;
    var minLon = double.infinity;
    var maxLat = double.negativeInfinity;
    var maxLon = double.negativeInfinity;
    for (final polygon in polygons) {
      // The outer ring bounds the polygon; holes lie inside it.
      for (final (lon, lat) in polygon.first) {
        minLat = math.min(minLat, lat);
        maxLat = math.max(maxLat, lat);
        minLon = math.min(minLon, lon);
        maxLon = math.max(maxLon, lon);
      }
    }
    if (polygons.isEmpty) {
      throw const FormatException('Empty outline');
    }
    return Outline._(polygons, (
      minLatitude: minLat,
      minLongitude: minLon,
      maxLatitude: maxLat,
      maxLongitude: maxLon,
    ));
  }

  /// Polygons of rings of (longitude, latitude); the first ring is the shore,
  /// the others are islands.
  final List<List<List<(double, double)>>> _polygons;

  final ({
    double minLatitude,
    double minLongitude,
    double maxLatitude,
    double maxLongitude,
  })
  bounds;

  /// True on the water: inside a shore ring and outside its islands.
  bool contains(double latitude, double longitude) {
    if (latitude < bounds.minLatitude ||
        latitude > bounds.maxLatitude ||
        longitude < bounds.minLongitude ||
        longitude > bounds.maxLongitude) {
      return false;
    }
    for (final polygon in _polygons) {
      if (_inRing(polygon.first, latitude, longitude) &&
          !polygon.skip(1).any((hole) => _inRing(hole, latitude, longitude))) {
        return true;
      }
    }
    return false;
  }

  /// Metres from the point to the nearest shore vertex; 0 on the water.
  /// Vertices of a simplified shore lie within tens of metres of each other,
  /// far below the ~1 km precision of an approximate position.
  double distanceMeters(double latitude, double longitude) {
    if (contains(latitude, longitude)) {
      return 0;
    }
    var best = double.infinity;
    for (final polygon in _polygons) {
      for (final (lon, lat) in polygon.first) {
        best = math.min(best, _haversine(latitude, longitude, lat, lon));
      }
    }
    return best;
  }

  static double _haversine(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371008.8;
    const rad = math.pi / 180;
    final dLat = (lat2 - lat1) * rad;
    final dLon = (lon2 - lon1) * rad;
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1 * rad) *
            math.cos(lat2 * rad) *
            math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.asin(math.sqrt(a));
  }

  /// Ray casting; a waterbody is small enough for planar geometry.
  static bool _inRing(List<(double, double)> ring, double lat, double lon) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final (xi, yi) = ring[i];
      final (xj, yj) = ring[j];
      if ((yi > lat) != (yj > lat) &&
          lon < (xj - xi) * (lat - yi) / (yj - yi) + xi) {
        inside = !inside;
      }
    }
    return inside;
  }

  static List<List<(double, double)>> _polygon(List<Object?> rings) {
    final polygon = [
      for (final ring in rings)
        [
          for (final point in ring! as List<Object?>)
            switch (point) {
              [final num lon, final num lat, ...] => (
                lon.toDouble(),
                lat.toDouble(),
              ),
              _ => throw const FormatException('Position expected'),
            },
        ],
    ];
    // A closed ring has at least four positions (GeoJSON, RFC 7946).
    if (polygon.isEmpty || polygon.any((ring) => ring.length < 4)) {
      throw const FormatException('Closed rings expected');
    }
    return polygon;
  }
}
