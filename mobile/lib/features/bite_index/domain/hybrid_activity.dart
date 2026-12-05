import 'dart:math' as math;

import 'package:fishtactix/core/units/depth_range.dart';
import 'package:fishtactix/features/bite_index/domain/activity_domain.dart';
import 'package:fishtactix/features/bite_index/domain/activity_solar_phase.dart';
import 'package:fishtactix/features/bite_index/domain/biological_functions.dart';
import 'package:fishtactix/features/bite_index/domain/thermal_layers.dart';

/// Frozen training-only parameters, shared with the Python research pipeline.
class HybridActivityModel {
  const new(this.json);

  final Map<String, Object?> json;
  String get species => json['scientific_name']! as String;
  int get trainingRows => json['training_rows']! as int;

  HybridAssessment assess(DateTime date, Map<String, Object?> facts) {
    final layers = activityThermalLayers(facts, date);
    if (layers.isNotEmpty) {
      HybridAssessment? best;
      for (final layer in layers) {
        final result = _assess(date, factsAtThermalLayer(facts, layer))
            .withThermalLayer(
              layer.depthM,
              'known_temperature_profile',
              layer.source,
              temperatureK: layer.temperatureK,
            );
        if (best == null || (result.index ?? -1) > (best.index ?? -1)) {
          best = result;
        }
      }
      return best!;
    }
    final depth = facts['fishing_depth_m'];
    if (depth is num &&
        depth > 0 &&
        facts['water_temperature_layer'] == 'surface_mixed') {
      final atDepth = {...facts}..remove('water_temperature');
      return _assess(date, atDepth).withThermalLayer(
        depth.toDouble(),
        'temperature_unknown_at_selected_depth',
        null,
      );
    }
    return _assess(date, facts).withThermalLayer(
      null,
      facts['water_temperature_layer'] == 'surface_mixed'
          ? 'surface_only'
          : 'layer_unspecified',
      null,
    );
  }

  HybridAssessment _assess(DateTime date, Map<String, Object?> facts) {
    final reference = _map(_map(json['references'])['${date.month}']);
    final neutral = {
      for (final key in facts.keys) key: reference[key] ?? facts[key],
    };
    final scores = predict(facts);
    final typical = predict(neutral);
    final encoder = _map(json['encoder']);
    final names =
        <String>{
          ..._strings(encoder['numeric']),
          ..._map(encoder['categories']).keys,
          ..._map(encoder['collections']).keys,
        }..removeWhere(
          (key) => ['taxon_', 'trait_', 'habitat_', 'bio_'].any(key.startsWith),
        );
    final known = names.where((key) => facts[key] != null).toList();
    final outside = <String>[];
    for (final entry in _map(json['numeric_ranges']).entries) {
      final value = facts[entry.key];
      final range = _numbers(entry.value);
      if (value is num &&
          (value < range.first - 1e-9 || value > range.last + 1e-9)) {
        outside.add(entry.key);
      }
    }
    if (!(json['training_months']! as List<Object?>).contains(date.month)) {
      outside.add('month');
    }
    final soft = json['domain_policy'] == 'soft-temperature-support/v1';
    final invalid = soft ? invalidActivityFacts(facts) : <String>[];
    final factor = soft
        ? temperatureSupportFactor(_map(json['numeric_ranges']), facts)
        : 1.0;
    final blocked =
        invalid.isNotEmpty ||
        (json['domain_policy'] == 'block-unsupported/v1' && outside.isNotEmpty);
    double? adjusted(double? value) =>
        value == null || blocked ? null : (value * factor).clamp(10, 85);
    return HybridAssessment(
      index: adjusted(_index(scores['fusion'], typical['fusion'])),
      scores: scores,
      branchIndices: {
        for (final name in scores.keys)
          name: adjusted(_index(scores[name], typical[name])),
      },
      known: known,
      missing: names.difference(known.toSet()).toList()..sort(),
      outside: outside,
      invalid: invalid,
      extrapolationFactor: factor,
      biology: biologicalCorrespondence(
        _map(json['biology_definitions']),
        facts,
      ),
    );
  }

  Map<String, double?> predict(Map<String, Object?> raw) {
    final supported = json['domain_policy'] == 'soft-temperature-support/v1'
        ? boundedActivityFacts(_map(json['numeric_ranges']), raw)
        : raw;
    final bioFeatures = _biology(supported);
    final facts = _effective(supported);
    final encoder = _map(json['encoder']);
    final x = <double>[];
    var known = 0;
    var dynamicKnown = 0;
    for (final key in _strings(encoder['numeric'])) {
      final value = facts[key];
      final number = value is bool
          ? (value ? 1.0 : 0.0)
          : value is num && value.isFinite
          ? value.toDouble()
          : null;
      final stats = _numbers(_map(encoder['stats'])[key]);
      x.addAll([
        if (number == null) 0 else (number - stats[0]) / stats[1],
        if (number == null) 0 else 1,
      ]);
      if (number != null) {
        known++;
        if (raw.containsKey(key)) dynamicKnown++;
      }
    }
    for (final entry in _map(encoder['categories']).entries) {
      final vocabulary = _strings(entry.value);
      final value = facts[entry.key];
      x.addAll(vocabulary.map((item) => item == value ? 1.0 : 0.0));
      final observed = vocabulary.contains(value);
      x.add(observed ? 1 : 0);
      if (observed) {
        known++;
        if (raw.containsKey(entry.key)) dynamicKnown++;
      }
    }
    for (final entry in _map(encoder['collections']).entries) {
      final value = facts[entry.key];
      x
        ..addAll(
          _strings(entry.value).map(
            (item) =>
                value is List<Object?> && value.contains(item) ? 1.0 : 0.0,
          ),
        )
        ..add(value is List<Object?> ? 1 : 0);
      if (value is List<Object?>) {
        known++;
        if (raw.containsKey(entry.key)) dynamicKnown++;
      }
    }
    x.addAll(
      _strings(encoder['species'])
          .map((name) => name == json['species'] ? 1.0 : 0.0),
    );
    final weights = _map(json['weights']);
    final a = _layer(x, weights['w1'], weights['b1']);
    final b = _layer(a, weights['w2'], weights['b2']);
    final eta =
        _dot(b, _numbers(weights['w3'])) + _numbers(weights['b3']).first;
    final neural = known == 0 || dynamicKnown == 0
        ? null
        : 4 / (1 + math.exp(-eta.clamp(-30, 30)));
    double? biology;
    if (json['biology_coefficients'] != null &&
        _strings(json['biology_names']).any(bioFeatures.containsKey)) {
      final names = _strings(json['biology_names']);
      biology = _dot([
        1,
        ...names.map((name) => bioFeatures[name] ?? 0),
        ...names.map((name) => bioFeatures.containsKey(name) ? 1.0 : 0.0),
      ], _numbers(json['biology_coefficients'])).clamp(0, 4);
    }
    double? fusion;
    if (biology == null) {
      fusion = neural;
    } else if (neural == null) {
      fusion = biology;
    } else if (json['fusion_coefficients'] != null) {
      final bv = biology - 2;
      final nv = neural - 2;
      fusion = _dot([
        1,
        bv,
        nv,
        bv * nv,
        (bv - nv).abs(),
        1,
        1,
        _strings(json['biology_names']).where(bioFeatures.containsKey).length /
            10,
        math.log(1 + (json['fusion_support'] as int? ?? trainingRows)),
      ], _numbers(json['fusion_coefficients'])).clamp(0, 4);
    }
    return {'biology': biology, 'neural': neural, 'fusion': fusion};
  }

  Map<String, double> _biology(Map<String, Object?> facts) {
    final results = biologicalCorrespondence(
      _map(json['biology_definitions']),
      facts,
    );
    final bioFeatures = {
      for (final entry in results.entries)
        if (entry.value.value != null) entry.key: entry.value.value!,
    };
    return bioFeatures;
  }

  Map<String, Object?> _effective(Map<String, Object?> facts) => {
    ...facts,
    ...?json['fixed_features'] as Map<String, Object?>?,
    if (json['use_biological_features'] == true)
      for (final entry in _biology(facts).entries)
        'bio_${entry.key}': entry.value,
  };
}

class HybridAssessment {
  const new({
    required this.index,
    required this.scores,
    required this.branchIndices,
    required this.known,
    required this.missing,
    required this.outside,
    this.biology = const {},
    this.invalid = const [],
    this.extrapolationFactor = 1,
    this.assessedDepthM,
    this.assessedTemperatureK,
    this.thermalScope = 'layer_unspecified',
    this.thermalSource,
  });

  final double? index;
  final Map<String, double?> scores;
  final Map<String, double?> branchIndices;
  final List<String> known;
  final List<String> missing;
  final List<String> outside;
  final List<String> invalid;
  final double extrapolationFactor;
  final double? assessedDepthM;
  final double? assessedTemperatureK;
  final String thermalScope;
  final String? thermalSource;

  HybridAssessment withThermalLayer(
    double? depth,
    String scope,
    String? source, {
    double? temperatureK,
  }) => HybridAssessment(
    index: index,
    scores: scores,
    branchIndices: branchIndices,
    known: known,
    missing: missing,
    outside: outside,
    biology: biology,
    invalid: invalid,
    extrapolationFactor: extrapolationFactor,
    assessedDepthM: depth,
    assessedTemperatureK: temperatureK,
    thermalScope: scope,
    thermalSource: source,
  );
  final Map<String, BiologicalFunctionResult> biology;
}

Map<String, Object?> _map(Object? value) => value! as Map<String, Object?>;
List<String> _strings(Object? value) =>
    (value! as List<Object?>).cast<String>();
List<double> _numbers(Object? value) =>
    (value! as List<Object?>).map((n) => (n! as num).toDouble()).toList();
double _dot(List<double> x, List<double> y) {
  if (x.length != y.length) {
    throw const FormatException('Hybrid parameter shape mismatch');
  }
  var value = 0.0;
  for (var i = 0; i < x.length; i++) {
    value += x[i] * y[i];
  }
  return value;
}

List<double> _layer(List<double> x, Object? matrix, Object? bias) {
  final weights = (matrix! as List<Object?>).map(_numbers).toList();
  final offsets = _numbers(bias);
  if (weights.length != x.length) {
    throw const FormatException('Hybrid layer shape mismatch');
  }
  return [
    for (var j = 0; j < offsets.length; j++)
      _tanh(_dot(x, [for (final row in weights) row[j]]) + offsets[j]),
  ];
}

double _tanh(double value) {
  if (value > 20) return 1;
  if (value < -20) return -1;
  final e = math.exp(2 * value);
  return (e - 1) / (e + 1);
}

double? _index(double? score, double? neutral) {
  if (score == null || neutral == null) return null;
  final p = (score / 4).clamp(1e-6, 1 - 1e-6);
  final q = (neutral / 4).clamp(1e-6, 1 - 1e-6);
  final delta = math.log(p / (1 - p)) - math.log(q / (1 - q));
  return (100 / (1 + math.exp(-delta))).clamp(10, 85);
}

/// Calendar features match source preparation and noon-UTC lunar phase.
/// Air temperature is deliberately never substituted for water temperature.
Map<String, Object?> currentActivityFacts(
  DateTime day, {
  double? latitude,
  double? longitude,
  double? waterTemperatureK,
  double? meanDepthM,
  Map<String, Object?> environment = const {},
}) {
  final calendar = DateTime.utc(day.year, day.month, day.day);
  final n = calendar.difference(DateTime.utc(day.year)).inDays + 1;
  final phase = 2 * math.pi * (n - 1) / 365.25;
  final noon = DateTime.utc(day.year, day.month, day.day, 12);
  final jd = noon.millisecondsSinceEpoch / 86400000 + 2440587.5;
  final t = (jd - 2451545) / 36525;
  double radians(double v) => (v % 360) * math.pi / 180;
  final d = radians(297.8501921 + 445267.1114034 * t);
  final m = radians(357.5291092 + 35999.0502909 * t);
  final mp = radians(134.9633964 + 477198.8675055 * t);
  final angle =
      (180 -
          d * 180 / math.pi -
          6.289 * math.sin(mp) +
          2.100 * math.sin(m) -
          1.274 * math.sin(2 * d - mp) -
          0.658 * math.sin(2 * d) -
          0.214 * math.sin(2 * mp) -
          0.110 * math.sin(d)) %
      360;
  double? dayLength;
  if (latitude != null && latitude.abs() <= 90) {
    final decl =
        23.44 * math.pi / 180 * math.sin(2 * math.pi * (284 + n) / 365);
    final lat = latitude * math.pi / 180;
    final cosH =
        (math.sin(-0.833 * math.pi / 180) - math.sin(lat) * math.sin(decl)) /
        (math.cos(lat) * math.cos(decl));
    dayLength = cosH <= -1
        ? 86400
        : cosH >= 1
        ? 0
        : 2 * math.acos(cosH) * 180 / math.pi / 15 * 3600;
  }
  return {
    'calendar_month': day.month.toDouble(),
    if (latitude != null &&
        longitude != null &&
        latitude.isFinite &&
        longitude.isFinite &&
        latitude.abs() <= 90 &&
        longitude.abs() <= 180)
      'verified_solar_phase': activitySolarPhase(day, latitude, longitude),
    for (final key in [
      'sea_level_pressure',
      'wind_speed',
      'relative_humidity',
      'precipitation',
    ])
      if (environment[key] case final num value
          when value.isFinite &&
              (key == 'sea_level_pressure' ? value > 0 : value >= 0) &&
              (key != 'relative_humidity' || value <= 1))
        key: value.toDouble(),
    // Provider facts retain their meanings even when the package has no weight.
    for (final key in [
      'air_temperature',
      'wind_gust',
      'wind_direction_deg',
      'cloud_cover',
      'thunder_probability',
      for (final hours in [3, 6, 12, 24, 48]) 'pressure_change_${hours}h',
    ])
      if (environment[key] case final num value when value.isFinite)
        key: value.toDouble(),
    for (final key in [
      'fishing_depth_m',
      'local_measured_water_depth_m',
      'habitat_layer_depth_m',
      'feeding_zone_depth_m',
      'dissolved_oxygen',
      'oxygen_supply_kg_s',
      'oxygen_demand_kg_s',
      'vegetation_fraction',
      'fish_age_years',
    ])
      if (environment[key] case final num value
          when value.isFinite &&
              value >= 0 &&
              (key != 'vegetation_fraction' || value <= 1))
        key: value.toDouble(),
    for (final key in ['current_class', 'verified_solar_phase'])
      if (environment[key] case final String value when value.isNotEmpty)
        key: value,
    if (readDepthRange(environment['working_depth_m'])
        case final DepthRange range)
      'working_depth_m': depthRangeJson(range),
    if (environment['water_temperature_profile']
        case final List<Object?> profile)
      'water_temperature_profile': profile,
    if (environment['water_temperature_layer'] case final String layer)
      'water_temperature_layer': layer,
    if (environment['available_food'] case final List<String> food)
      'available_food': food,
    'time_sin': math.sin(2 * math.pi * (day.hour * 60 + day.minute) / 1440),
    'time_cos': math.cos(2 * math.pi * (day.hour * 60 + day.minute) / 1440),
    if (meanDepthM != null && meanDepthM.isFinite && meanDepthM >= 0)
      'waterbody_mean_depth_m': meanDepthM,
    'season_sin': math.sin(phase),
    'season_cos': math.cos(phase),
    'moon_illuminated_fraction': (1 + math.cos(angle * math.pi / 180)) / 2,
    'day_length': ?dayLength,
    if (waterTemperatureK != null &&
        waterTemperatureK.isFinite &&
        waterTemperatureK > 0)
      'water_temperature': waterTemperatureK,
  };
}
