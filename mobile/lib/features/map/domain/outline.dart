import 'dart:math' as math;

/// A mapped water surface or river axis for finding a
/// saved waterbody under a tapped point without a network.
class Outline {
  const new _(this._polygons, this.bounds, {this.isCenterLine = false});

  /// Accepts polygon surfaces and explicit LineString/MultiLineString axes.
  factory fromGeoJson(Map<String, Object?> geometry) {
    final coordinates = geometry['coordinates'];
    if (coordinates is! List<Object?>) {
      throw const FormatException('GeoJSON coordinates expected');
    }
    final centreLine =
        geometry['type'] == 'LineString' ||
        geometry['type'] == 'MultiLineString';
    final polygons = switch (geometry['type']) {
      'LineString' => [
        [_line(coordinates)],
      ],
      'MultiLineString' => [
        for (final line in coordinates) [_line(line! as List<Object?>)],
      ],
      'Polygon' => [_polygon(coordinates)],
      'MultiPolygon' => [
        for (final p in coordinates) _polygon(p! as List<Object?>),
      ],
      _ => throw const FormatException('Water surface or river line expected'),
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
    if (!minLat.isFinite) {
      throw const FormatException('Empty geometry');
    }
    return Outline._(polygons, (
      minLatitude: minLat,
      minLongitude: minLon,
      maxLatitude: maxLat,
      maxLongitude: maxLon,
    ), isCenterLine: centreLine);
  }

  /// Polygons of rings of (longitude, latitude); the first ring is the shore,
  /// the others are islands.
  final List<List<List<(double, double)>>> _polygons;

  /// An axis is not a measured water surface.
  final bool isCenterLine;

  final ({
    double minLatitude,
    double minLongitude,
    double maxLatitude,
    double maxLongitude,
  })
  bounds;

  /// True on the water: inside a shore ring and outside its islands.
  bool contains(double latitude, double longitude) {
    if (isCenterLine) return false;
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

  /// Metres to the nearest shore or river-axis segment; zero inside a surface.
  double distanceMeters(double latitude, double longitude) {
    if (contains(latitude, longitude)) {
      return 0;
    }
    var best = double.infinity;
    for (final polygon in _polygons) {
      for (final ring in polygon) {
        for (var i = 1; i < ring.length; i++) {
          best = math.min(
            best,
            _segmentDistance(latitude, longitude, ring[i - 1], ring[i]),
          );
        }
      }
    }
    return best;
  }

  static double pointDistanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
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

  static double _segmentDistance(
    double latitude,
    double longitude,
    (double, double) a,
    (double, double) b,
  ) {
    const mPerDegree = 111195.08;
    final kx = mPerDegree * math.cos(latitude * math.pi / 180);
    double dx(double lon) => ((lon - longitude + 180) % 360 - 180) * kx;
    final ax = dx(a.$1);
    final ay = (a.$2 - latitude) * mPerDegree;
    final bx = dx(b.$1);
    final by = (b.$2 - latitude) * mPerDegree;
    final sx = bx - ax;
    final sy = by - ay;
    final length = sx * sx + sy * sy;
    final t = length == 0
        ? 0.0
        : (-(ax * sx + ay * sy) / length).clamp(0.0, 1.0);
    return math.sqrt(math.pow(ax + t * sx, 2) + math.pow(ay + t * sy, 2));
  }

  static List<(double, double)> _line(List<Object?> coordinates) {
    final points = [
      for (final point in coordinates)
        switch (point) {
          [final num lon, final num lat, ...] => (
            lon.toDouble(),
            lat.toDouble(),
          ),
          _ => throw const FormatException('Position expected'),
        },
    ];
    if (points.length < 2 ||
        points.any(
          (p) =>
              !p.$1.isFinite ||
              !p.$2.isFinite ||
              p.$1 < -180 ||
              p.$1 > 180 ||
              p.$2 < -90 ||
              p.$2 > 90,
        )) {
      throw const FormatException('Valid river line expected');
    }
    return points;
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
