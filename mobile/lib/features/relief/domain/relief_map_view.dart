import 'dart:convert';

import 'package:fishtactix/features/relief/domain/relief_snapshot.dart';

/// A display projection of one dataset, retaining original geometries.
class ReliefMapView {
  const new({
    required this.body,
    required this.dataset,
    required this.collection,
    required this.key,
    this.partial = false,
    this.scoped = false,
    this.attributions = const [],
    this.surveyDates = const [],
    this.checkedAt,
    this.profile = false,
  });

  factory empty(String body, String dataset) => ReliefMapView(
    body: body,
    dataset: dataset,
    key: '$body/$dataset/empty',
    collection: const {'type': 'FeatureCollection', 'features': <Object?>[]},
  );

  factory fromSnapshots(
    String body,
    String dataset,
    List<ReliefSnapshot> snapshots,
  ) {
    if (snapshots.any((s) => s.waterbodyId != body || s.datasetId != dataset)) {
      throw const FormatException('Foreign map relief source');
    }
    final roots = snapshots.where((s) => s.scopeKey == 'waterbody').toList();
    if (roots.length != 1) return ReliefMapView.empty(body, dataset);
    final root = roots.single;
    if ({
      'provider_disabled',
      'unsupported_source',
      'unavailable',
    }.contains(root.status)) {
      return ReliefMapView.empty(body, dataset);
    }
    final selected = <ReliefSnapshot>[];
    var partial = false;
    var scoped = false;
    if (root.status == 'current' &&
        root.artifact?['status'] != 'scope_too_large') {
      selected.add(root);
    } else {
      scoped = true;
      final parts = {
        for (final row in snapshots.where((s) => s.scopeKey != 'waterbody'))
          row.scopeKey: row,
      };
      for (final scope in root.availableScopes) {
        final part = parts[scope.key];
        if (part == null ||
            part.status != 'current' ||
            !scope.matches(part.artifact?['scope']) ||
            part.artifact?['status'] == 'scope_too_large') {
          partial = true;
          continue;
        }
        selected.add(part);
      }
    }
    String? identity;
    final features = <Map<String, Object?>>[];
    final ids = <String>{};
    final attributions = <String>{};
    final dates = <String>{};
    DateTime? checked;
    for (final row in selected) {
      final artifact = row.artifact!;
      final source = jsonEncode([
        for (final key in [
          'source_sha256',
          'licence',
          'attribution',
          'data_date',
          'quality',
          'scale',
          'vertical_reference',
        ])
          artifact[key],
      ]);
      if (identity != null && identity != source) {
        throw const FormatException('Mixed relief sources on the map');
      }
      identity = source;
      partial |= (artifact['excluded_zone_count'] as num? ?? 0) > 0;
      if (artifact['attribution'] case final String value
          when value.isNotEmpty) {
        attributions.add(value);
      }
      if (artifact['data_date'] case final String value
          when DateTime.tryParse(value) != null) {
        dates.add(value);
      }
      if (checked == null || row.checkedAt.isBefore(checked)) {
        checked = row.checkedAt;
      }
      final collection =
          artifact['feature_collection']! as Map<String, Object?>;
      for (final raw in collection['features']! as List<Object?>) {
        final feature = raw! as Map<String, Object?>;
        final properties = feature['properties']! as Map<String, Object?>;
        final kind = properties['kind'];
        final type = switch (kind) {
          'depth_class_boundary' => 'boundary',
          'local_depression_candidate' ||
          'local_deeper_class_candidate' => 'deeper',
          'local_rise_candidate' ||
          'local_shallower_class_candidate' => 'shallower',
          _ => throw const FormatException('Unknown relief map feature'),
        };
        final id = '$dataset/${row.scopeKey}/${feature['id']}';
        if (!ids.add(id)) {
          throw const FormatException('Duplicate relief map feature');
        }
        features.add({
          ...feature,
          'id': id,
          'properties': {...properties, 'relief_type': type},
        });
      }
    }
    return ReliefMapView(
      body: body,
      dataset: dataset,
      key: jsonEncode([
        body,
        dataset,
        partial,
        for (final s in snapshots)
          [s.scopeKey, s.status, s.revision, s.checkedAt.toIso8601String()],
      ]),
      collection: {'type': 'FeatureCollection', 'features': features},
      partial: partial,
      scoped: scoped,
      attributions: attributions.toList()..sort(),
      surveyDates: dates.toList()..sort(),
      checkedAt: checked,
    );
  }

  static const profileDataset = 'measured-profile';

  /// The same public facts row as the cached waterbody depths.
  static ReliefMapView? fromProfile(String body, Object? raw) {
    if (raw
        case {
          'revision': final String revision,
          'features': final List<Object?> features,
        }
        when RegExp(r'^[0-9a-f]{64}$').hasMatch(revision) &&
            features.isNotEmpty &&
            features.length <= 200) {
      final projected = <Map<String, Object?>>[];
      for (final feature in features) {
        if (feature case {
          'type': 'Feature',
          'geometry': {
            'type': final String type,
            'coordinates': final List<Object?> coordinates,
          },
          'properties': {'kind': final String kind},
        }) {
          final points = type == 'Point' ? <Object?>[coordinates] : coordinates;
          final reliefType = switch ((kind, type)) {
            ('slope_break_candidate', 'Point' || 'LineString') =>
              'profile-break',
            ('channel_axis_candidate', 'LineString') => 'profile-channel',
            _ => null,
          };
          if (reliefType == null ||
              points.length < (type == 'Point' ? 1 : 2) ||
              points.length > 512 ||
              points.any((point) => !_profilePoint(point))) {
            return null;
          }
          projected.add({
            'type': 'Feature',
            'geometry': {'type': type, 'coordinates': coordinates},
            'properties': {'relief_type': reliefType},
          });
        } else {
          return null;
        }
      }
      return ReliefMapView(
        body: body,
        dataset: profileDataset,
        key: '$body/$profileDataset/$revision',
        collection: {'type': 'FeatureCollection', 'features': projected},
        profile: true,
      );
    }
    return null;
  }

  static bool _profilePoint(Object? raw) => switch (raw) {
    [final num lon, final num lat] => lon.abs() <= 180 && lat.abs() <= 90,
    _ => false,
  };

  final String body;
  final String dataset;
  final String key;
  final Map<String, Object?> collection;
  final bool partial;
  final bool scoped;
  final List<String> attributions;
  final List<String> surveyDates;
  final DateTime? checkedAt;
  final bool profile;
  bool get hasFeatures => (collection['features']! as List<Object?>).isNotEmpty;
}
