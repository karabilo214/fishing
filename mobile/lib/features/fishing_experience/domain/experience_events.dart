import 'dart:convert';

/// Derives events only from completed, sourced hourly intervals.
/// Saved forecast intervals retain their forecast provenance.
class ExperienceEvents {
  static Map<String, Object?> derive({
    required List<Map<String, Object?>> rows,
    required DateTime now,
    required Map<String, Object?> policy,
  }) {
    final utc = now.toUtc();
    final target = DateTime.utc(utc.year, utc.month, utc.day, utc.hour);
    final hours = <DateTime, Map<String, Object?>>{};
    final conflicts = <DateTime>{};
    for (final row in rows) {
      final end = DateTime.parse(row['end']! as String);
      if (!end.isUtc ||
          row['duration_seconds'] != 3600 ||
          (row['source_ids'] as List<Object?>?)?.isNotEmpty != true) {
        throw const FormatException('Sourced UTC hourly intervals required');
      }
      if (end.isAfter(target) ||
          end.minute != 0 ||
          end.second != 0 ||
          end.millisecond != 0 ||
          end.microsecond != 0) {
        continue;
      }
      final old = hours[end];
      if (old != null && _encoded(old) != _encoded(row)) conflicts.add(end);
      hours[end] = row;
    }
    conflicts.forEach(hours.remove);
    double? value(DateTime end, String key, double lower, double upper) {
      final v = hours[end]?[key];
      return v is num && v.isFinite && v >= lower && v <= upper
          ? v.toDouble()
          : null;
    }

    final facts = <String, Object?>{};
    final missing = <String>[];
    bool? lowerBound;
    final rain = value(target, 'precipitation_m', 0, .2);
    if (rain != null && rain > 0) {
      facts['rain_intensity'] =
          rain < (policy['light_rain_upper_m_per_hour']! as num)
          ? 'light'
          : rain <= (policy['moderate_rain_upper_m_per_hour']! as num)
          ? 'moderate'
          : 'heavy';
      var duration = 0;
      var end = target;
      while (true) {
        final v = value(end, 'precipitation_m', 0, .2);
        if (v == null ||
            v <= 0 ||
            v > (policy['moderate_rain_upper_m_per_hour']! as num)) {
          break;
        }
        duration++;
        end = end.subtract(const Duration(hours: 1));
      }
      facts['rain_duration_hours'] = duration;
      lowerBound = value(end, 'precipitation_m', 0, .2) == null;
      final requiredDays = (policy['preceding_hot_days']! as num).toInt();
      final hotDays = <bool>[];
      for (var block = 0; block < requiredDays; block++) {
        final values = [
          for (var h = 0; h < 24; h++)
            value(
              end.subtract(Duration(hours: block * 24 + h)),
              'air_temperature_k',
              193.15,
              333.15,
            ),
        ];
        if (values.any((v) => v == null)) break;
        final maximum = values.cast<double>().reduce((a, b) => a > b ? a : b);
        hotDays.add(maximum >= (policy['hot_air_k']! as num));
      }
      if (hotDays.length == requiredDays &&
          value(end, 'precipitation_m', 0, .2) == 0) {
        final firstCold = hotDays.indexOf(false);
        facts['preceding_hot_days'] = firstCold < 0 ? requiredDays : firstCold;
      } else {
        missing.add('preceding_hot_days');
      }
    } else {
      missing.addAll(['rain_duration_hours', 'preceding_hot_days']);
    }
    final water = [
      for (var h = 0; h < 25; h++)
        value(
          target.subtract(Duration(hours: h)),
          'water_temperature_k',
          273.15,
          313.15,
        ),
    ];
    if (water.every((v) => v != null)) {
      final change = water.first! - water.last!;
      facts['water_temperature_trend'] =
          change.abs() <= (policy['stable_water_change_k_per_day']! as num)
          ? 'stable'
          : change > 0
          ? 'warming'
          : 'cooling';
      if (change <= -(policy['rapid_cooling_k_per_day']! as num)) {
        facts['water_temperature_change_24h'] = 'rapid_cooling';
      }
    } else {
      missing.add('water_temperature_trend');
    }
    return {
      'facts': facts,
      'history_target': '${target.toIso8601String().substring(0, 19)}+00:00',
      'conflicting_hours': conflicts.length,
      'rain_duration_is_lower_bound': lowerBound,
      'missing': missing..sort(),
      'threshold_policy': 'experience-event-engineering/v1',
      'thresholds_scientifically_established': false,
    };
  }

  static String _encoded(Object? value) => jsonEncode(_canonical(value));
  static Object? _canonical(Object? value) {
    if (value is Map<String, Object?>) {
      final keys = value.keys.toList()..sort();
      return {for (final key in keys) key: _canonical(value[key])};
    }
    if (value is List<Object?>) return value.map(_canonical).toList();
    return value;
  }
}
