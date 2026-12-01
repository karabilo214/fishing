/// Observation support and data validity have different meanings.
Map<String, Object?> boundedActivityFacts(
  Map<String, Object?> ranges,
  Map<String, Object?> facts,
) => {
  for (final entry in facts.entries)
    entry.key: entry.value is num && ranges[entry.key] is List<Object?>
        ? _bounded(entry.value! as num, ranges[entry.key]! as List<Object?>)
        : entry.value,
};

num _bounded(num value, List<Object?> range) =>
    value.isFinite && range.length == 2
    ? value.clamp(range[0]! as num, range[1]! as num)
    : value;

List<String> invalidActivityFacts(Map<String, Object?> facts) {
  final invalid = <String>[];
  for (final entry in facts.entries) {
    final value = entry.value;
    if (value is num && !value.isFinite) invalid.add(entry.key);
  }
  final water = facts['water_temperature'];
  // Same open-water input envelope as SurfaceTemperature.fromJson.
  if (water != null && (water is! num || water < 273.15 || water > 313.15)) {
    invalid.add('water_temperature');
  }
  return invalid.toSet().toList();
}

/// Parameter-free distance normalization; not a measured physiological law.
/// Colder and hotter conditions lose activity relative to the supported edge.
double temperatureSupportFactor(
  Map<String, Object?> ranges,
  Map<String, Object?> facts,
) {
  final temperature = facts['water_temperature'];
  final range = ranges['water_temperature'];
  if (temperature is! num || range is! List<Object?> || range.length != 2) {
    return 1;
  }
  final lo = (range[0]! as num).toDouble();
  final hi = (range[1]! as num).toDouble();
  if (hi <= lo) return 1;
  final distance = temperature < lo
      ? lo - temperature
      : temperature > hi
      ? temperature - hi
      : 0.0;
  return (hi - lo) / (hi - lo + distance);
}
