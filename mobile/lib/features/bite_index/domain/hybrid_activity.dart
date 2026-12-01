import 'dart:math' as math;

/// Frozen training-only parameters, shared with the Python research pipeline.
class HybridActivityModel {
  const new(this.json);

  final Map<String, Object?> json;
  String get species => json['scientific_name']! as String;
  int get trainingRows => json['training_rows']! as int;

  HybridAssessment assess(DateTime date, Map<String, Object?> facts) {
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
    return HybridAssessment(
      index: _index(scores['fusion'], typical['fusion']),
      scores: scores,
      branchIndices: {
        for (final name in scores.keys)
          name: _index(scores[name], typical[name]),
      },
      known: known,
      missing: names.difference(known.toSet()).toList()..sort(),
      outside: outside,
    );
  }

  Map<String, double?> predict(Map<String, Object?> raw) {
    final bioFeatures = _biology(raw);
    final facts = _effective(raw);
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
        bioFeatures.length / 10,
        math.log(1 + (json['fusion_support'] as int? ?? trainingRows)),
      ], _numbers(json['fusion_coefficients'])).clamp(0, 4);
    }
    return {'biology': biology, 'neural': neural, 'fusion': fusion};
  }

  Map<String, double> _biology(Map<String, Object?> facts) {
    final bioFeatures = <String, double>{};
    for (final entry in _map(json['biology_definitions']).entries) {
      final definition = _map(entry.value);
      final value = facts[definition['field']];
      if (value == null) continue;
      final kind = definition['kind'];
      if (kind == 'range' && value is num && value.isFinite) {
        final range = _numbers(definition['preferred_range']);
        bioFeatures[entry.key] = value >= range[0] && value <= range[1] ? 1 : 0;
      } else if (kind == 'category') {
        bioFeatures[entry.key] =
            (definition['preferred']! as List<Object?>).contains(value) ? 1 : 0;
      }
    }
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
  });

  final double? index;
  final Map<String, double?> scores;
  final Map<String, double?> branchIndices;
  final List<String> known;
  final List<String> missing;
  final List<String> outside;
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
  double? waterTemperatureK,
  double? meanDepthM,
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
