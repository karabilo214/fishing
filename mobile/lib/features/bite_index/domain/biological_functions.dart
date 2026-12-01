import 'dart:math' as math;

const biologicalComponents = [
  'temperature',
  'oxygen',
  'reproductive_phase',
  'growth_metabolism',
  'habitat_depth',
  'feeding_depth',
  'food_base',
  'daily_behavior',
  'current',
  'vegetation',
];

class BiologicalFunctionResult {
  const new(this.value, this.missing, this.source);
  final double? value;
  final List<String> missing;
  final String? source;
}

/// Source correspondence features, without fixed activity bonuses.
Map<String, BiologicalFunctionResult> biologicalCorrespondence(
  Map<String, Object?> definitions,
  Map<String, Object?> facts,
) => {
  for (final name in biologicalComponents)
    name: _evaluate(definitions[name], facts),
};

BiologicalFunctionResult _evaluate(Object? raw, Map<String, Object?> facts) {
  if (raw is! Map<String, Object?> || raw['source'] is! String) {
    return const BiologicalFunctionResult(null, [
      'source_biological_parameters',
    ], null);
  }
  final source = raw['source']! as String;
  if (source.isEmpty) {
    return const BiologicalFunctionResult(null, [
      'source_biological_parameters',
    ], null);
  }
  BiologicalFunctionResult unknown(String reason) =>
      BiologicalFunctionResult(null, [reason], source);
  final kind = raw['kind'];
  if (kind == 'all') {
    final children = raw['components'];
    if (children is! List<Object?> || children.isEmpty) {
      return unknown('invalid_component_definition');
    }
    final parts = children.map((d) => _evaluate(d, facts)).toList();
    if (parts.any((r) => r.value == null)) {
      return BiologicalFunctionResult(
        null,
        parts.expand((r) => r.missing).toSet().toList(),
        source,
      );
    }
    return BiologicalFunctionResult(
      parts.map((r) => r.value!).reduce(math.min),
      const [],
      source,
    );
  }
  final field = raw['field'];
  final fields = raw['fields'] is List<Object?>
      ? (raw['fields']! as List<Object?>).whereType<String>().toList()
      : field is String
      ? [field]
      : <String>[];
  if (fields.isEmpty) return unknown('invalid_component_definition');
  final missing = fields.where((k) => facts[k] == null).toList();
  if (missing.isNotEmpty) {
    return BiologicalFunctionResult(null, missing, source);
  }
  final value = facts[fields.first];
  double? number(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
  final n = number(value);
  double? score;
  if (kind == 'range' || kind == 'smooth_range') {
    final range = raw['preferred_range'];
    if (range is! List<Object?> || range.length != 2) {
      return unknown('invalid_component_definition');
    }
    final lo = number(range[0]);
    final hi = number(range[1]);
    if (n == null || lo == null || hi == null || lo >= hi) {
      return unknown('invalid_component_input');
    }
    if (kind == 'smooth_range') {
      final width = number(raw['width']);
      if (width == null || width <= 0) {
        return unknown('source_biological_parameters');
      }
      final distance = n < lo
          ? lo - n
          : n > hi
          ? n - hi
          : 0.0;
      score = math.exp(-0.5 * math.pow(distance / width, 2));
    } else {
      score = n >= lo && n <= hi ? 1 : 0;
    }
  } else if (kind == 'optimum') {
    final optimum = number(raw['optimum']);
    final width = number(raw['width']);
    if (n == null || optimum == null || width == null || width <= 0) {
      return unknown('invalid_component_input');
    }
    score = math.exp(-0.5 * math.pow((n - optimum) / width, 2));
  } else if (kind == 'supply_demand') {
    if (fields.length != 2 ||
        raw['supply_unit'] == null ||
        raw['supply_unit'] != raw['demand_unit']) {
      return unknown('incompatible_supply_demand_units');
    }
    final supply = number(facts[fields[0]]);
    final demand = number(facts[fields[1]]);
    if (supply == null || demand == null || supply < 0 || demand <= 0) {
      return unknown('invalid_component_input');
    }
    score = math.min(1, supply / demand);
  } else if (kind == 'category') {
    final preferred = raw['preferred'];
    if (preferred is! List<Object?> || preferred.isEmpty) {
      return unknown('source_biological_parameters');
    }
    score = preferred.contains(value) ? 1 : 0;
  } else if (kind == 'food_overlap') {
    final preferred = raw['preferred'];
    if (value is! List<Object?> ||
        preferred is! List<Object?> ||
        preferred.isEmpty) {
      return unknown('invalid_component_input');
    }
    score =
        preferred.toSet().intersection(value.toSet()).length /
        preferred.toSet().length;
  } else if (kind == 'growth') {
    final k = number(raw['growth_k_per_year']);
    if (n == null || n < 0 || k == null || k <= 0) {
      return unknown('invalid_component_input');
    }
    // Normalized von Bertalanffy growth derivative: an energy-demand proxy.
    score = math.exp(-k * n);
  } else if (kind == 'fraction') {
    if (n == null || n < 0 || n > 1) return unknown('invalid_component_input');
    score = raw['preferred_present'] == false ? 1 - n : n;
  }
  if (score == null || !score.isFinite) {
    return unknown('unsupported_component_kind');
  }
  return BiologicalFunctionResult(score.clamp(0, 1), const [], source);
}
