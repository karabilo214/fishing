import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';

enum CastingPriority { low, medium, high }

class CastingPhotoZone {
  const new({
    required this.polygon,
    required this.distanceMinM,
    required this.distanceMaxM,
    required this.depthMinM,
    required this.depthMaxM,
    required this.quality,
    this.partialDepthCoverage = false,
  });

  factory fromJson(Map<String, Object?> data) {
    final raw = data['polygon'];
    if (raw is! List<Object?> || raw.length != 4) {
      throw const FormatException('Invalid projected zone.');
    }
    final zone = CastingPhotoZone(
      polygon: List.unmodifiable(
        raw.map((point) {
          if (point is! List<Object?> || point.length != 2) {
            throw const FormatException('Invalid frame point.');
          }
          return (x: _number(point[0], 1), y: _number(point[1], 1));
        }),
      ),
      distanceMinM: _number(data['distance_min_m'], 200),
      distanceMaxM: _number(data['distance_max_m'], 200),
      depthMinM: _number(data['depth_min_m'], 655.33),
      depthMaxM: data['depth_max_m'] == null
          ? null
          : _number(data['depth_max_m'], 655.33),
      quality: data['quality']! as int,
      partialDepthCoverage: data['partial_depth_coverage'] as bool? ?? false,
    );
    if (zone.distanceMaxM <= zone.distanceMinM ||
        (zone.depthMaxM != null && zone.depthMaxM! < zone.depthMinM) ||
        zone.quality < 1 ||
        zone.quality > 100) {
      throw const FormatException('Invalid casting range or depth.');
    }
    return zone;
  }

  final List<FramePoint> polygon;
  final double distanceMinM;
  final double distanceMaxM;
  final double depthMinM;
  final double? depthMaxM;
  final int quality;
  final bool partialDepthCoverage;

  static double _number(Object? value, double max) {
    if (value is! num || !value.isFinite || value < 0 || value > max) {
      throw const FormatException('Invalid projected zone measurement.');
    }
    return value.toDouble();
  }

  Map<String, Object?> toJson() => {
    'polygon': [
      for (final point in polygon) [point.x, point.y],
    ],
    'distance_min_m': distanceMinM,
    'distance_max_m': distanceMaxM,
    'depth_min_m': depthMinM,
    'depth_max_m': depthMaxM,
    'quality': quality,
    if (partialDepthCoverage) 'partial_depth_coverage': true,
  };
}

class CastingPhotoInput {
  const new({
    required this.method,
    required this.targetSpecies,
    required this.candidates,
  });

  factory fromJson(Map<String, Object?> data) {
    final method = data['method'];
    final target = data['target_species'];
    final list = data['candidates'];
    if (!const [
          'float',
          'fly',
          'spinning',
          'feeder',
          'carp',
        ].contains(method) ||
        target != null &&
            (target is! String || !_scientificName.hasMatch(target)) ||
        list is! List<Object?> ||
        list.isEmpty ||
        list.length > limit) {
      throw const FormatException('Invalid casting analysis.');
    }
    return CastingPhotoInput(
      method: method! as String,
      targetSpecies: target as String?,
      candidates: List.unmodifiable(
        list.map(
          (zone) => CastingPhotoZone.fromJson(zone! as Map<String, Object?>),
        ),
      ),
    );
  }

  static const limit = 16;
  static final _scientificName = RegExp(r'^[A-Z][a-z]{1,40} [a-z]{1,40}$');

  final String method;
  final String? targetSpecies;
  final List<CastingPhotoZone> candidates;

  static String? validTarget(String? name) =>
      name != null && _scientificName.hasMatch(name) ? name : null;

  CastingPhotoZone? selected(int? index) =>
      index == null || index < 0 || index >= candidates.length
      ? null
      : candidates[index];

  Map<String, Object?> toJson() => {
    'method': method,
    'target_species': targetSpecies,
    'candidates': [for (final zone in candidates) zone.toJson()],
  };
}
