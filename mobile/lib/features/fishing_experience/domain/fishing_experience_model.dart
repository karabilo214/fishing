import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';

/// Preserves the trained model and applies a separately versioned expert layer.
class FishingExperienceModel extends HybridActivityModel {
  const new(super.json, this.engine, this.family);
  final FishingExperienceEngine engine;
  final String? family;

  Map<String, Object?> experienceFacts(
    Map<String, Object?> facts,
    HybridAssessment base,
  ) {
    final fixed = json['fixed_features'] as Map<String, Object?>? ?? const {};
    final environments = [
      for (final pair in [
        ('habitat_freshwater', 'freshwater'),
        ('habitat_brackish', 'brackish'),
        ('habitat_marine', 'marine'),
      ])
        if (fixed[pair.$1] == true || fixed[pair.$1] == 1) pair.$2,
    ];
    return <String, Object?>{
      ...facts,
      if (engine.json['species_environments'] is Map<String, Object?>)
        'taxon_environments':
            (engine.json['species_environments']!
                as Map<String, Object?>)[species] ??
            (environments.isEmpty ? null : environments),
      if (facts['verified_solar_phase'] != null)
        'diel_phase': facts['verified_solar_phase'],
      if (base.thermalScope != 'temperature_unknown_at_selected_depth')
        'water_temperature_k':
            ?(base.assessedTemperatureK ?? facts['water_temperature']),
    };
  }

  @override
  HybridAssessment assess(DateTime date, Map<String, Object?> facts) {
    final base = super.assess(date, facts);
    final scope = family ?? engine.familyFor(species);
    if (scope == null || base.index == null) return base;
    final occupied = <String>{
      // Keep the existing thermal suitability and depth policy authoritative.
      if (base.known.contains('water_temperature') ||
          base.biology['temperature']?.value != null)
        'thermal_event',
      // A clock counterfactual must not silently switch the selected depth.
      if (base.thermalScope == 'known_temperature_profile') 'daily_activity',
    };
    final result = {
      'base_model_version': json['_base_model_version'],
      ...engine.evaluate(
        family: scope,
        species: species,
        facts: experienceFacts(facts, base),
        occupiedGroups: occupied,
      ),
      if (facts['_experience_history_audit'] is Map<String, Object?>)
        'event_history': facts['_experience_history_audit'],
    };
    final applied = (result['applied']! as List<Object?>)
        .cast<Map<String, Object?>>();
    if (applied.isEmpty) {
      return ExperienceAssessment(base, base.index, {
        ...result,
        'base_index': base.index,
        'effective_delta': 0.0,
        'base_validation_applies_to_adjusted_index': true,
      });
    }
    final groups = applied.map((r) => r['mechanism_group']).toSet();
    const dependencies = {
      'daily_activity': [
        'time_sin',
        'time_cos',
        'diel_phase',
        'verified_solar_phase',
      ],
      'rain_recovery': ['precipitation', 'reported_weather_label'],
      'surface_mixing': ['wind_speed'],
      'visibility': ['secchi_depth'],
      'flow_habitat': ['current_class'],
      'habitat_cover': ['vegetation'],
      'food_pulse': ['available_food'],
    };
    final reference =
        (json['references']! as Map<String, Object?>)['${date.month}']!
            as Map<String, Object?>;
    final neutral = {...facts};
    final replaced = <String>[];
    for (final group in groups) {
      for (final field in dependencies[group] ?? const <String>[]) {
        if (facts[field] == null) continue;
        neutral[field] = reference[field];
        replaced.add(field);
      }
    }
    // This is a computational reference, not invented environmental history.
    // It replaces the existing same-factor contribution before the expert one.
    final neutralBase = replaced.isEmpty ? base : super.assess(date, neutral);
    if (neutralBase.index == null) {
      return ExperienceAssessment(base, base.index, {
        ...result,
        'delta': 0.0,
        'applied': <Object?>[],
        'base_index': base.index,
        'effective_delta': 0.0,
        'reason': 'no_supported_counterfactual',
        'base_validation_applies_to_adjusted_index': true,
      });
    }
    final desired = FishingExperienceEngine.applyIndex(
      neutralBase.index,
      result,
    )!;
    final policy = engine.json['policy']! as Map<String, Object?>;
    final cap = policy['maximum_absolute_adjustment']! as num;
    final change = (desired - base.index!).clamp(-cap, cap).toDouble();
    final adjusted = (base.index! + change).clamp(10, 85).toDouble();
    return ExperienceAssessment(base, adjusted, {
      ...result,
      'base_index': base.index,
      'neutralized_base_index': neutralBase.index,
      'neutralized_fields': replaced..sort(),
      'effective_delta': adjusted - base.index!,
      'base_validation_applies_to_adjusted_index': false,
    });
  }
}

class ExperienceAssessment extends HybridAssessment {
  new(HybridAssessment base, double? adjusted, this.experience)
    : super(
        index: adjusted,
        scores: base.scores,
        branchIndices: base.branchIndices,
        known: base.known,
        missing: base.missing,
        outside: base.outside,
        biology: base.biology,
        invalid: base.invalid,
        extrapolationFactor: base.extrapolationFactor,
        assessedDepthM: base.assessedDepthM,
        assessedTemperatureK: base.assessedTemperatureK,
        thermalScope: base.thermalScope,
        thermalSource: base.thermalSource,
      );
  final Map<String, Object?> experience;
}
