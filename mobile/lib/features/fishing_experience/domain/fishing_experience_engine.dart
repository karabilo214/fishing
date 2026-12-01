import 'dart:convert';

/// Expert adjustments are engineering policy, never measured effect sizes.
class FishingExperienceEngine {
  new(String content) : json = jsonDecode(content) as Map<String, Object?> {
    if (json['schema'] != 'fishing-experience-rules/v1' ||
        json['experimental'] != true ||
        json['version'] is! String) {
      throw const FormatException(
        'Unsupported Fishing Experience Engine package',
      );
    }
    final policy = json['policy']! as Map<String, Object?>;
    final cap = (policy['maximum_absolute_adjustment']! as num).toDouble();
    final transfer = (policy['family_transfer_membership']! as num).toDouble();
    if (!cap.isFinite ||
        cap < 0 ||
        cap > 30 ||
        !transfer.isFinite ||
        transfer < 0 ||
        transfer > 1) {
      throw const FormatException('Invalid experience policy');
    }
    for (final rule in rules) {
      if (rule['status'] != 'experimental_expert_rule') continue;
      final weight = rule['initial_weight'];
      final confidence = rule['confidence'];
      if (![-10, -5, -2, 0, 2, 5, 10].contains(weight) ||
          confidence is! num ||
          !confidence.isFinite ||
          confidence < 0 ||
          confidence > 1) {
        throw const FormatException('Invalid experimental experience rule');
      }
      for (final raw in rule['conditions']! as List<Object?>) {
        final c = raw! as Map<String, Object?>;
        if (c['field'] is! String ||
            ![
              'eq',
              'in',
              'overlaps',
              'gte',
              'lte',
              'between',
            ].contains(c['op'])) {
          throw const FormatException('Invalid experience condition');
        }
      }
    }
  }

  final Map<String, Object?> json;
  String get version => json['version']! as String;
  List<Map<String, Object?>> get rules =>
      (json['rules']! as List<Object?>).cast<Map<String, Object?>>();
  String? familyFor(String species) =>
      (json['taxonomy']! as Map<String, Object?>)[species] as String?;

  /// Unknown inputs remain unknown; one mechanism has at most one contribution.
  Map<String, Object?> evaluate({
    required String family,
    required String species,
    required Map<String, Object?> facts,
    Set<String> occupiedGroups = const {},
  }) {
    final candidates = <String, List<Map<String, Object?>>>{};
    final skipped = <Map<String, Object?>>[];
    final missing = <String>{};
    final policy = json['policy']! as Map<String, Object?>;
    for (final rule in rules) {
      if (!(rule['families']! as List<Object?>).contains(family) ||
          ((rule['excluded_species'] as List<Object?>?) ?? []).contains(
            species,
          )) {
        continue;
      }
      final scope = (rule['species'] as List<Object?>?) ?? [];
      if (scope.isNotEmpty && !scope.contains(species)) continue;
      final group = rule['mechanism_group']! as String;
      if (occupiedGroups.contains(group)) {
        skipped.add({'id': rule['id'], 'reason': 'factor_already_used'});
        continue;
      }
      if (rule['status'] != 'experimental_expert_rule') {
        skipped.add({'id': rule['id'], 'reason': 'not_released'});
        continue;
      }
      final match = _matches(rule['conditions']! as List<Object?>, facts);
      if (match.$1 != 'matched') {
        if (match.$1 == 'missing') {
          missing.addAll(match.$2);
          skipped.add({
            'id': rule['id'],
            'reason': 'missing_conditions',
            'fields': match.$2,
          });
        }
        continue;
      }
      var membership = 1.0;
      final observed = (rule['observed_species'] as List<Object?>?) ?? [];
      if (observed.isNotEmpty && !observed.contains(species)) {
        if (rule['family_transfer_allowed'] != true) continue;
        membership = (policy['family_transfer_membership']! as num).toDouble();
      }
      final transferred = membership != 1;
      const eventFields = {
        'preceding_hot_days',
        'rain_duration_hours',
        'water_temperature_trend',
        'water_temperature_change_24h',
        'warming_duration_days',
      };
      final modelledHistory =
          facts['_experience_history_kind'] == 'saved_forecast_intervals' &&
          (rule['conditions']! as List<Object?>)
              .cast<Map<String, Object?>>()
              .any((c) => eventFields.contains(c['field']));
      if (modelledHistory) {
        membership *=
            (policy['modelled_history_membership'] as num?)?.toDouble() ?? .5;
      }
      final weight = rule['initial_weight']! as num;
      final confidence = rule['confidence']! as num;
      final candidate = <String, Object?>{
        'id': rule['id'],
        'mechanism_group': group,
        'weight': weight,
        'confidence': confidence,
        'membership': membership,
        'delta': weight * confidence * membership,
        'source_ids': rule['source_ids'],
        'family_transferred': transferred,
        'modelled_history': modelledHistory,
      };
      candidates.putIfAbsent(group, () => []).add(candidate);
    }
    final applied = <Map<String, Object?>>[];
    final groups = candidates.keys.toList()..sort();
    for (final group in groups) {
      final items = candidates[group]!;
      final signs = items
          .map((r) => (r['delta']! as num).sign)
          .where((v) => v != 0)
          .toSet();
      if (signs.length > 1) {
        skipped.addAll(
          items.map((r) => {'id': r['id'], 'reason': 'conflicting_directions'}),
        );
        continue;
      }
      items.sort((a, b) {
        final size = (b['delta']! as num).abs().compareTo(
          (a['delta']! as num).abs(),
        );
        return size != 0
            ? size
            : (a['id']! as String).compareTo(b['id']! as String);
      });
      applied.add(items.first);
      skipped.addAll(
        items.skip(1).map((r) => {'id': r['id'], 'reason': 'correlated_rule'}),
      );
    }
    final cap = policy['maximum_absolute_adjustment']! as num;
    final delta = applied
        .fold<double>(0, (sum, r) => sum + (r['delta']! as num).toDouble())
        .clamp(-cap, cap)
        .toDouble();
    return {
      'schema': 'fishing-experience-assessment/v1',
      'version': version,
      'experimental': true,
      'delta': delta,
      'applied': applied,
      'skipped': skipped,
      'missing': missing.toList()..sort(),
    };
  }

  static double? applyIndex(double? base, Map<String, Object?> result) {
    if (base == null) return null;
    if (!base.isFinite || base < 10 || base > 85) {
      throw const FormatException('Existing activity scale required');
    }
    return (base + (result['delta']! as num)).clamp(10, 85).toDouble();
  }

  static (String, List<String>) _matches(
    List<Object?> conditions,
    Map<String, Object?> facts,
  ) {
    final missing = <String>{};
    for (final raw in conditions) {
      final c = raw! as Map<String, Object?>;
      final field = c['field']! as String;
      final actual = facts[field];
      if (actual == null) {
        missing.add(field);
        continue;
      }
      final expected = c['value'];
      var good = false;
      switch (c['op']) {
        case 'eq':
          good = actual == expected;
        case 'in':
          good = (expected! as List<Object?>).contains(actual);
        case 'overlaps':
          good =
              actual is List<Object?> &&
              actual.any((v) => (expected! as List<Object?>).contains(v));
        case 'gte':
        case 'lte':
        case 'between':
          if (actual is! num || !actual.isFinite) {
            missing.add(field);
            continue;
          }
          if (c['op'] == 'gte') {
            good = actual >= (expected! as num);
          } else if (c['op'] == 'lte') {
            good = actual <= (expected! as num);
          } else {
            final bounds = expected! as List<Object?>;
            good =
                actual >= (bounds[0]! as num) && actual <= (bounds[1]! as num);
          }
        default:
          throw const FormatException('Unsupported experience condition');
      }
      if (!good) return ('not_matched', []);
    }
    return missing.isEmpty
        ? ('matched', [])
        : ('missing', missing.toList()..sort());
  }
}
