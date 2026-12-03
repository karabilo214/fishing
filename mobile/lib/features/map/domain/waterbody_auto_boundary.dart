import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/map/domain/outline.dart';

/// A source contour, not a guarantee of physical shoreline accuracy.
class WaterbodyAutoBoundary {
  new _(
    this.waterbodyId,
    this.kind,
    this.sourceId,
    this.sourceRecord,
    this.geometrySha256,
    this.revision,
    this._outline,
    this._rings,
  );
  factory fromJson(Map<String, Object?> data, {required String waterbodyId}) {
    if (data['schema_version'] != 'waterbody-auto-boundary/v1' ||
        data['waterbody_id'] != waterbodyId ||
        data['status'] != 'available' ||
        data['reason'] != null ||
        data['basis'] != 'mapped_source_contour') {
      throw const FormatException('Auto-completion boundary unavailable.');
    }
    final kind = data['kind'];
    final source = data['source'];
    final geometryJson = data['geometry_json'];
    final geometrySha = data['geometry_sha256'];
    final revision = data['revision'];
    if (kind is! String ||
        !const [
          'lake',
          'reservoir',
          'regulated_lake',
          'river',
          'sea',
          'ocean',
        ].contains(kind) ||
        source is! Map<String, Object?> ||
        source['id'] is! String ||
        source['record'] is! String ||
        geometryJson is! String ||
        geometrySha is! String ||
        revision is! String) {
      throw const FormatException('Invalid boundary metadata.');
    }
    final sourceId = source['id']! as String;
    final sourceRecord = source['record']! as String;
    if (sourceId.isEmpty ||
        sourceRecord.isEmpty ||
        sha256.convert(utf8.encode(geometryJson)).toString() != geometrySha ||
        sha256
                .convert(
                  utf8.encode(
                    jsonEncode([
                      waterbodyId,
                      kind,
                      sourceId,
                      sourceRecord,
                      geometrySha,
                    ]),
                  ),
                )
                .toString() !=
            revision) {
      throw const FormatException('Boundary receipt mismatch.');
    }
    final geometry = jsonDecode(geometryJson);
    if (geometry is! Map<String, Object?> ||
        geometry['type'] != 'MultiPolygon' ||
        geometry['coordinates'] is! List<Object?>) {
      throw const FormatException('Complete surface required.');
    }
    final rings = <List<(double, double)>>[];
    for (final polygon in geometry['coordinates']! as List<Object?>) {
      if (polygon is! List<Object?> || polygon.isEmpty) {
        throw const FormatException('Invalid boundary polygon.');
      }
      for (final raw in polygon) {
        if (raw is! List<Object?> || raw.length < 4) {
          throw const FormatException('Invalid boundary ring.');
        }
        final ring = <(double, double)>[];
        for (final point in raw) {
          if (point is! List<Object?> ||
              point.length != 2 ||
              point[0] is! num ||
              point[1] is! num) {
            throw const FormatException('Invalid boundary point.');
          }
          final lon = (point[0]! as num).toDouble();
          final lat = (point[1]! as num).toDouble();
          if (!lon.isFinite ||
              !lat.isFinite ||
              lon < -180 ||
              lon > 180 ||
              lat <= -90 ||
              lat >= 90) {
            throw const FormatException('Unsupported boundary point.');
          }
          ring.add((lon, lat));
        }
        if (ring.first != ring.last) {
          throw const FormatException('Closed boundary required.');
        }
        var area = 0.0;
        var minLon = 180.0;
        var maxLon = -180.0;
        for (var i = 1; i < ring.length; i++) {
          final a = ring[i - 1];
          final b = ring[i];
          if ((a.$1 - b.$1).abs() >= 180) {
            throw const FormatException('Dateline boundary unsupported.');
          }
          area += a.$1 * b.$2 - b.$1 * a.$2;
          minLon = math.min(minLon, b.$1);
          maxLon = math.max(maxLon, b.$1);
        }
        if (area == 0 || maxLon - minLon >= 180) {
          throw const FormatException('Unsupported boundary extent.');
        }
        rings.add(List.unmodifiable(ring));
      }
    }
    if (rings.isEmpty) throw const FormatException('Empty boundary.');
    final outline = Outline.fromGeoJson(geometry);
    if (outline.bounds.maxLongitude - outline.bounds.minLongitude >= 180) {
      throw const FormatException('Dateline extent unsupported.');
    }
    return WaterbodyAutoBoundary._(
      waterbodyId,
      kind,
      sourceId,
      sourceRecord,
      geometrySha,
      revision,
      outline,
      List.unmodifiable(rings),
    );
  }
  final String waterbodyId;
  final String kind;
  final String sourceId;
  final String sourceRecord;
  final String geometrySha256;
  final String revision;
  final Outline _outline;
  final List<List<(double, double)>> _rings;
  double get thresholdM => switch (kind) {
    'lake' || 'reservoir' || 'regulated_lake' => 1000,
    'river' => 2000,
    'sea' || 'ocean' => 5000,
    _ => throw const FormatException('Unknown threshold.'),
  };
  double distanceMeters(double latitude, double longitude) {
    if (_outline.contains(latitude, longitude)) return 0;
    var distance = double.infinity;
    for (final ring in _rings) {
      for (var i = 1; i < ring.length; i++) {
        distance = math.min(
          distance,
          _segment(latitude, longitude, ring[i - 1], ring[i]),
        );
      }
    }
    return distance;
  }

  static double _bearing(double lat1, double lon1, double lat2, double lon2) {
    const rad = math.pi / 180;
    final a = lat1 * rad;
    final b = lat2 * rad;
    final d = (lon2 - lon1) * rad;
    return math.atan2(
      math.sin(d) * math.cos(b),
      math.cos(a) * math.sin(b) - math.sin(a) * math.cos(b) * math.cos(d),
    );
  }

  static double _segment(
    double lat,
    double lon,
    (double, double) a,
    (double, double) b,
  ) {
    const radius = 6371008.8;
    final length = Outline.pointDistanceMeters(a.$2, a.$1, b.$2, b.$1) / radius;
    final fromA = Outline.pointDistanceMeters(a.$2, a.$1, lat, lon) / radius;
    final angle =
        _bearing(a.$2, a.$1, lat, lon) - _bearing(a.$2, a.$1, b.$2, b.$1);
    final cross = math.asin(
      (math.sin(fromA) * math.sin(angle)).clamp(-1.0, 1.0),
    );
    final along = math.atan2(
      math.sin(fromA) * math.cos(angle),
      math.cos(fromA),
    );
    if (length == 0 || along < 0 || along > length) {
      return math.min(
        fromA * radius,
        Outline.pointDistanceMeters(b.$2, b.$1, lat, lon),
      );
    }
    return cross.abs() * radius;
  }
}
