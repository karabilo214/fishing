import 'dart:math' as math;

/// A latitude/longitude rectangle (WGS 84).
class GeoBounds {
  const new({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  final double south;
  final double west;
  final double north;
  final double east;
}

/// Zoom range of a saved area. Tiles of the base map stop at
/// [OfflineArea.maxTileZoom]; closer zooms stretch them, so they need no
/// download.
class ZoomRange {
  const new(this.min, this.max);

  /// From a little wider than the current view down to the most detailed
  /// tiles.
  factory around(double currentZoom) {
    final max = OfflineArea.maxTileZoom.toDouble();
    final min = math.max(0, currentZoom.floor() - 2).toDouble();
    return ZoomRange(math.min(min, max), max);
  }

  final double min;
  final double max;
}

/// Web Mercator tiles covering [bounds] at every zoom of [zooms]: what the
/// map library will download, counted before asking it.
int tileCount(GeoBounds bounds, ZoomRange zooms) {
  var total = 0;
  for (var z = zooms.min.floor(); z <= zooms.max.floor(); z++) {
    final n = 1 << z;
    final x0 = _tileX(bounds.west, n);
    final x1 = _tileX(bounds.east, n);
    final y0 = _tileY(bounds.north, n);
    final y1 = _tileY(bounds.south, n);
    total += (x1 - x0 + 1) * (y1 - y0 + 1);
  }
  return total;
}

int _tileX(double longitude, int n) =>
    ((longitude + 180) / 360 * n).floor().clamp(0, n - 1);

int _tileY(double latitude, int n) {
  // Web Mercator stops at about ±85.05°.
  final lat = latitude.clamp(-85.0511, 85.0511) * math.pi / 180;
  final y = (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2;
  return (y * n).floor().clamp(0, n - 1);
}

/// A base map area saved on the phone for use without a network.
class OfflineArea {
  const new({
    required this.id,
    required this.basemapId,
    required this.bounds,
    required this.zooms,
    required this.createdAt,
    required this.bytes,
    required this.complete,
  });

  /// The most detailed tiles of the base map (OpenFreeMap serves up to 14).
  static const maxTileZoom = 14;

  final int id;

  /// Areas of another base map do not show on the current one.
  final String basemapId;
  final GeoBounds bounds;
  final ZoomRange zooms;
  final DateTime createdAt;
  final int bytes;
  final bool complete;
}
