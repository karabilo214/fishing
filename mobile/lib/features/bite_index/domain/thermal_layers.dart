import 'package:fishtactix/core/units/depth_range.dart';

/// A known layer supplied by a measurement or hydrology/model adapter.
class ActivityThermalLayer {
  const new(this.depthM, this.temperatureK, this.source, {this.oxygenKgM3});
  final double depthM;
  final double temperatureK;
  final String source;
  final double? oxygenKgM3;
}

List<ActivityThermalLayer> activityThermalLayers(
  Map<String, Object?> facts,
  DateTime target,
) {
  final range = readDepthRange(facts['working_depth_m']);
  final selected = facts['fishing_depth_m'];
  final chosen = selected is num && selected.isFinite && selected >= 0
      ? selected.toDouble()
      : null;
  if (chosen == null && range == null) return const [];
  if (chosen != null &&
      range != null &&
      (chosen < range.minM || chosen > range.maxM)) {
    return const [];
  }
  final profile = facts['water_temperature_profile'];
  if (profile is! List<Object?>) return const [];
  final layers = <ActivityThermalLayer>[];
  for (final raw in profile) {
    if (raw is! Map<String, Object?>) continue;
    final depth = raw['depth_m'];
    final temperature = raw['temperature_k'];
    final source = raw['source_id'];
    final method = raw['method'];
    final stamp = raw['valid_at'];
    if (depth is! num ||
        !depth.isFinite ||
        depth < 0 ||
        temperature is! num ||
        !temperature.isFinite ||
        temperature < 273.15 ||
        temperature > 313.15 ||
        source is! String ||
        source.isEmpty ||
        !{'measured', 'modelled'}.contains(method) ||
        stamp is! String) {
      continue;
    }
    final at = DateTime.tryParse(stamp);
    if (!RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(stamp) ||
        at == null ||
        at.toUtc().toIso8601String().substring(0, 10) !=
            target.toUtc().toIso8601String().substring(0, 10)) {
      continue;
    }
    final limit = facts['local_measured_water_depth_m'];
    if (limit is num && depth > limit) continue;
    final oxygen = raw['dissolved_oxygen_kg_m3'];
    layers.add(
      ActivityThermalLayer(
        depth.toDouble(),
        temperature.toDouble(),
        source,
        oxygenKgM3: oxygen is num && oxygen.isFinite && oxygen >= 0
            ? oxygen.toDouble()
            : null,
      ),
    );
  }
  layers.sort((a, b) => a.depthM.compareTo(b.depthM));
  if (chosen == null) {
    return [
      for (final layer in layers)
        if (layer.depthM >= range!.minM && layer.depthM <= range.maxM) layer,
    ];
  }
  for (final layer in layers) {
    if ((layer.depthM - chosen).abs() < 1e-6) return [layer];
  }
  for (var i = 1; i < layers.length; i++) {
    final a = layers[i - 1];
    final b = layers[i];
    if (a.depthM < chosen && chosen < b.depthM) {
      final fraction = (chosen - a.depthM) / (b.depthM - a.depthM);
      return [
        ActivityThermalLayer(
          chosen,
          a.temperatureK + fraction * (b.temperatureK - a.temperatureK),
          '${a.source}+${b.source}:interpolated',
        ),
      ];
    }
  }
  // There is no extrapolation of temperature below the deepest known layer.
  return const [];
}

Map<String, Object?> factsAtThermalLayer(
  Map<String, Object?> facts,
  ActivityThermalLayer layer,
) => {
  for (final entry in facts.entries)
    if (!{
      'water_temperature_profile',
      'water_temperature',
      'dissolved_oxygen',
    }.contains(entry.key))
      entry.key: entry.value,
  'water_temperature': layer.temperatureK,
  'habitat_layer_depth_m': layer.depthM,
  if (layer.oxygenKgM3 != null) 'dissolved_oxygen': layer.oxygenKgM3,
};
