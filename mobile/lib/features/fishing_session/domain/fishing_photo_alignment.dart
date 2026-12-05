import 'dart:math' as math;

import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/map/domain/outline.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

/// A user-confirmed estimate for an image without a device camera receipt.
class FishingPhotoAlignment {
  new({
    required this.point,
    required this.heading,
    required this.tilt,
    required this.fieldOfView,
    required this.height,
    List<FramePoint> visibleWater = const [],
  }) : visibleWater = List.unmodifiable(visibleWater) {
    if (!point.latitude.isFinite ||
        point.latitude.abs() >= 90 ||
        !point.longitude.isFinite ||
        point.longitude.abs() > 180 ||
        !_between(heading, 0, 360) ||
        !_between(tilt, -30, 70) ||
        !_between(fieldOfView, 20, 130) ||
        !_between(height, .5, 30) ||
        (visibleWater.isNotEmpty && !validVisibleWater(visibleWater))) {
      throw const FormatException('Invalid photo alignment.');
    }
  }

  factory fromJson(Map<String, Object?> data) => FishingPhotoAlignment(
    point: GridPoint(
      (data['latitude']! as num).toDouble(),
      (data['longitude']! as num).toDouble(),
    ),
    heading: (data['heading']! as num).toDouble(),
    tilt: (data['tilt']! as num).toDouble(),
    fieldOfView: (data['field_of_view']! as num).toDouble(),
    height: (data['height_m']! as num).toDouble(),
    visibleWater: [
      for (final pair in data['visible_water'] as List<Object?>? ?? const [])
        _framePoint(pair),
    ],
  );

  final GridPoint point;
  final double heading;
  final double tilt;
  final double fieldOfView;
  final double height;
  final List<FramePoint> visibleWater;

  static const maxWaterVertices = 24;

  static FramePoint _framePoint(Object? pair) {
    if (pair case [final num x, final num y]) {
      return (x: x.toDouble(), y: y.toDouble());
    }
    throw const FormatException('Invalid visible water point.');
  }

  static bool validVisibleWater(List<FramePoint> points) {
    if (points.length < 3 || points.length > maxWaterVertices) return false;
    var twiceArea = 0.0;
    for (var i = 0; i < points.length; i++) {
      final a = points[i];
      final b = points[(i + 1) % points.length];
      if (!_between(a.x, 0, 1) || !_between(a.y, 0, 1) || a == b) {
        return false;
      }
      twiceArea += a.x * b.y - a.y * b.x;
      for (var j = i + 2; j < points.length; j++) {
        if (i == 0 && j == points.length - 1) continue;
        if (_intersect(a, b, points[j], points[(j + 1) % points.length])) {
          return false;
        }
      }
    }
    return twiceArea.abs() >= .002;
  }

  static bool _intersect(
    FramePoint a,
    FramePoint b,
    FramePoint c,
    FramePoint d,
  ) {
    if (math.max(a.x, b.x) < math.min(c.x, d.x) ||
        math.max(c.x, d.x) < math.min(a.x, b.x) ||
        math.max(a.y, b.y) < math.min(c.y, d.y) ||
        math.max(c.y, d.y) < math.min(a.y, b.y)) {
      return false;
    }
    double side(FramePoint p, FramePoint q, FramePoint r) =>
        (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x);
    return side(a, b, c) * side(a, b, d) <= 0 &&
        side(c, d, a) * side(c, d, b) <= 0;
  }

  static const castingPointInset = .04;

  /// Samples distinct parts of the visible water in the coordinate system of
  /// the original frame. The model can choose a sample without moving it.
  late final List<FramePoint> castingPoints = _castingPoints();

  List<FramePoint> _castingPoints() {
    if (visibleWater.isEmpty) return const [];
    const offsets = [4, 2, 6, 1, 3, 5, 7];
    final points = <FramePoint>[];
    for (var row = 0; row < 3; row++) {
      for (var column = 0; column < 3; column++) {
        final candidates = [
          for (final y in offsets)
            for (final x in offsets)
              (
                x: ((column * 8 + x) * 100 / 24).round() / 100,
                y: ((row * 8 + y) * 100 / 24).round() / 100,
              ),
        ].where(_hasCastingClearance).toList();
        if (candidates.isEmpty) continue;
        final samples = [candidates.removeAt(0)];
        while (samples.length < 3 && candidates.isNotEmpty) {
          double separation(FramePoint point) => samples
              .map((sample) {
                final dx = point.x - sample.x;
                final dy = point.y - sample.y;
                return dx * dx + dy * dy;
              })
              .reduce(math.min);
          final farthest = candidates.reduce(
            (a, b) => separation(a) >= separation(b) ? a : b,
          );
          if (separation(farthest) < .01) break;
          samples.add(farthest);
          candidates.remove(farthest);
        }
        points.addAll(samples);
      }
    }
    return List.unmodifiable(points);
  }

  bool _hasCastingClearance(FramePoint point) {
    const inset = castingPointInset;
    if (!_between(point.x, inset, 1 - inset) ||
        !_between(point.y, inset, 1 - inset)) {
      return false;
    }
    var inside = false;
    for (var i = 0; i < visibleWater.length; i++) {
      final a = visibleWater[i];
      final b = visibleWater[(i + 1) % visibleWater.length];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final t =
          (((point.x - a.x) * dx + (point.y - a.y) * dy) / (dx * dx + dy * dy))
              .clamp(0.0, 1.0);
      final nearestX = point.x - (a.x + t * dx);
      final nearestY = point.y - (a.y + t * dy);
      if (nearestX * nearestX + nearestY * nearestY <= inset * inset) {
        return false;
      }
      if ((a.y > point.y) != (b.y > point.y) &&
          point.x < a.x + (point.y - a.y) * dx / dy) {
        inside = !inside;
      }
    }
    return inside;
  }

  FishingPhotoAlignment withView({
    required double tilt,
    required List<FramePoint> visibleWater,
    double? heading,
  }) => FishingPhotoAlignment(
    point: point,
    heading: heading ?? this.heading,
    tilt: tilt,
    fieldOfView: fieldOfView,
    height: height,
    visibleWater: visibleWater,
  );

  static const defaultTilt = 8.0;
  static const defaultFieldOfView = 60.0;
  static const double _radians = math.pi / 180;

  static bool _between(double value, double min, double max) =>
      value.isFinite && value >= min && value <= max;

  /// Scores a draft direction by the mapped water visible from the point.
  /// An axis or an all-water panorama does not establish a direction.
  static double? suggestedHeading(GridPoint point, Outline? outline) {
    if (outline == null || outline.isCenterLine) return null;
    const latitudeScale = 111195.0;
    final longitudeScale = latitudeScale * math.cos(point.latitude * _radians);
    if (longitudeScale.abs() < 1) return null;
    double? bestHeading;
    var bestScore = 0;
    var lowestScore = 100;
    for (var bearing = 0; bearing < 360; bearing += 10) {
      final radians = bearing * _radians;
      var score = 0;
      for (final distance in [15, 30, 60, 100, 160, 250]) {
        final latitude =
            point.latitude + distance * math.cos(radians) / latitudeScale;
        final longitude =
            (point.longitude +
                    distance * math.sin(radians) / longitudeScale +
                    540) %
                360 -
            180;
        if (outline.contains(latitude, longitude)) score++;
      }
      lowestScore = math.min(lowestScore, score);
      if (score > bestScore) {
        bestScore = score;
        bestHeading = bearing.toDouble();
      }
    }
    return bestScore > lowestScore ? bestHeading : null;
  }

  FishingPhotoProjection projection(double aspectRatio) {
    final bearing = heading * _radians;
    final down = tilt * _radians;
    final sinBearing = math.sin(bearing);
    final cosBearing = math.cos(bearing);
    final sinTilt = math.sin(down);
    final cosTilt = math.cos(down);
    final focalX = .5 / math.tan(fieldOfView * _radians / 2);
    return FishingPhotoProjection(
      right: (east: cosBearing, north: -sinBearing, up: 0),
      up: (
        east: sinBearing * sinTilt,
        north: cosBearing * sinTilt,
        up: cosTilt,
      ),
      forward: (
        east: sinBearing * cosTilt,
        north: cosBearing * cosTilt,
        up: -sinTilt,
      ),
      focalX: focalX,
      focalY: focalX * aspectRatio,
      center: (x: .5, y: .5),
    );
  }

  Map<String, Object?> toJson() => {
    'latitude': point.latitude,
    'longitude': point.longitude,
    'heading': heading,
    'tilt': tilt,
    'field_of_view': fieldOfView,
    'height_m': height,
    if (visibleWater.isNotEmpty)
      'visible_water': [
        for (final point in visibleWater) [point.x, point.y],
      ],
  };
}
