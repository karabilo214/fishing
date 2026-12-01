import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:uuid/uuid.dart';

class HybridBundle {
  new(String content, {this.localizedNames = const {}, this.experience})
    : version = sha256
          .convert(
            utf8.encode(
              experience == null ? content : '$content\n${experience.version}',
            ),
          )
          .toString(),
      baseVersion = sha256.convert(utf8.encode(content)).toString(),
      json = jsonDecode(content) as Map<String, Object?> {
    if (json['format'] != 'experimental-hybrid-mobile/v1' ||
        json['experimental'] != true) {
      throw const FormatException('Unsupported hybrid activity package');
    }
  }

  final String version;
  final String baseVersion;
  final Map<String, Object?> json;
  final FishingExperienceEngine? experience;
  final Map<String, Object?> localizedNames;
  List<HybridActivityModel> get models => (json['models']! as List<Object?>)
      .map((m) => _model(m! as Map<String, Object?>))
      .toList();
  HybridActivityModel _model(Map<String, Object?> data, {String? family}) {
    final engine = experience;
    return engine == null
        ? HybridActivityModel(data)
        : FishingExperienceModel(
            {...data, '_base_model_version': baseVersion},
            engine,
            family,
          );
  }

  HybridActivityModel? modelFor(String name, {String? family}) {
    final raw = json['shared_model'];
    if (raw is! Map<String, Object?>) {
      return models.where((m) => m.species == name).firstOrNull;
    }
    final taxa = json['taxa']! as Map<String, Object?>;
    final taxon = taxa[name] as Map<String, Object?>?;
    final context =
        taxon?['context'] as Map<String, Object?>? ??
        {'taxon_name': name, 'taxon_family': ?family};
    final groups = raw['reference_groups']! as Map<String, Object?>;
    final key = [
      'species/$name',
      'family/${context['taxon_family']}',
      'order/${context['taxon_order']}',
      'all',
    ].firstWhere(groups.containsKey);
    final profiles = raw['biology_profiles']! as Map<String, Object?>;
    final support = raw['species_support']! as Map<String, Object?>;
    return _model({
      ...raw,
      'scientific_name': name,
      'fixed_features': context,
      'references': groups[key],
      'biology_definitions': profiles[name] ?? <String, Object?>{},
      'cohort': 'shared/$name',
      'direct_species_support': support[name] ?? 0,
    }, family: context['taxon_family'] as String?);
  }

  String displayName(String name, String language) {
    final locale = language.toLowerCase().split(RegExp('[-_]')).first;
    final taxa = json['taxa'] as Map<String, Object?>?;
    final taxon = taxa?[name] as Map<String, Object?>?;
    final names = taxon?['names'] as Map<String, Object?>?;
    final reviewed = localizedNames[name] as Map<String, Object?>?;
    for (final value in [reviewed?[locale], names?[locale]]) {
      if (value is! String || value.trim().isEmpty) continue;
      final label = value.trim();
      if ((locale == 'ru' || locale == 'uk') &&
          (!RegExp('[А-Яа-яЁёІіЇїЄєҐґ]').hasMatch(label) ||
              RegExp('[A-Za-z]').hasMatch(label))) {
        continue;
      }
      return label[0].toUpperCase() + label.substring(1);
    }
    return name;
  }

  List<Map<String, Object?>> validation(String cohort) {
    if (cohort.startsWith('shared/')) {
      final all = json['shared_validation']! as Map<String, Object?>;
      final bySpecies = all['by_species']! as Map<String, Object?>;
      final specific = bySpecies[cohort.substring(7)] as Map<String, Object?>?;
      return [
        {
          ...specific ?? all,
          'scheme': 'future_time',
          'transferred': specific == null,
        },
      ];
    }
    return (json['validation']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .where((v) => v['cohort'] == cohort)
        .toList();
  }
}

final hybridBundleProvider = FutureProvider<HybridBundle>((ref) async {
  final files = await Future.wait([
    rootBundle.loadString('assets/models/hybrid_activity.json'),
    rootBundle.loadString('assets/models/fish_names.json'),
    rootBundle.loadString('assets/models/fishing_experience.json'),
  ]);
  final labels = jsonDecode(files[1]) as Map<String, Object?>;
  return HybridBundle(
    files[0],
    localizedNames: labels['names']! as Map<String, Object?>,
    experience: FishingExperienceEngine(files[2]),
  );
});

final activityClockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(minutes: 1), (_) => DateTime.now());
});

/// Saves a forecast before its result; outcomes never change its inputs.
class ActivityChecksRepository {
  const new(this.db);
  final AppDatabase db;

  Future<void> save({
    required String owner,
    required String waterbody,
    required String species,
    required String version,
    required DateTime at,
    required Map<String, Object?> inputs,
    required HybridAssessment prediction,
    Map<String, Object?>? presenceContext,
    Map<String, Object?>? waterTemperatureProvenance,
    Map<String, Object?>? environmentProvenance,
  }) async {
    await db
        .into(db.activityChecks)
        .insert(
          ActivityChecksCompanion.insert(
            id: const Uuid().v4(),
            ownerId: owner,
            waterbodyId: waterbody,
            species: species,
            modelVersion: version,
            inputs: jsonEncode({
              'schema': 'activity-input-snapshot/v1',
              'local_date': at.toIso8601String().split('T').first,
              'recorded_at': at.toUtc().toIso8601String(),
              'facts': inputs,
              'presence_context': ?presenceContext,
              'provenance': {
                for (final field in inputs.keys)
                  field:
                      environmentProvenance?[field] ??
                      (field == 'water_temperature' &&
                              waterTemperatureProvenance != null
                          ? waterTemperatureProvenance
                          : _conditionProvenance(field)),
              },
            }),
            prediction: jsonEncode({
              'index': prediction.index,
              if (prediction is ExperienceAssessment)
                'fishing_experience': prediction.experience,
              'scores': prediction.scores,
              'branches': prediction.branchIndices,
              'known': prediction.known,
              'missing': prediction.missing,
              'outside': prediction.outside,
              'invalid': prediction.invalid,
              'extrapolation_factor': prediction.extrapolationFactor,
              'thermal_scope': prediction.thermalScope,
              'assessed_depth_m': prediction.assessedDepthM,
              'thermal_source': prediction.thermalSource,
              'biology_components': {
                for (final entry in prediction.biology.entries)
                  entry.key: {
                    'value': entry.value.value,
                    'missing': entry.value.missing,
                    'source': entry.value.source,
                  },
              },
            }),
            createdAt: at.toUtc(),
          ),
        );
  }

  Stream<List<ActivityCheck>> watch(String owner, String waterbody) =>
      (db.select(db.activityChecks)
            ..where(
              (r) => r.ownerId.equals(owner) & r.waterbodyId.equals(waterbody),
            )
            ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]))
          .watch();

  Future<void> result({
    required String owner,
    required String id,
    required int count,
    required double minutes,
    required DateTime at,
  }) async {
    if (count < 0 ||
        !minutes.isFinite ||
        minutes <= 0 ||
        !(minutes * 60).isFinite) {
      throw ArgumentError('Nonnegative count and positive duration required');
    }
    final row =
        await (db.select(db.activityChecks)
              ..where((r) => r.id.equals(id) & r.ownerId.equals(owner)))
            .getSingleOrNull();
    if (row == null || at.toUtc().isBefore(row.createdAt)) {
      throw ArgumentError('Existing owned prospective forecast required');
    }
    // Completed results are immutable.
    final updated =
        await (db.update(db.activityChecks)..where(
              (r) =>
                  r.id.equals(id) &
                  r.ownerId.equals(owner) &
                  r.reportedAt.isNull(),
            ))
            .write(
              ActivityChecksCompanion(
                observedCount: Value(count),
                durationSeconds: Value(minutes * 60),
                reportedAt: Value(at.toUtc()),
              ),
            );
    if (updated != 1) throw StateError('Activity result already recorded');
  }
}

final activityChecksRepositoryProvider = Provider<ActivityChecksRepository>(
  (ref) => ActivityChecksRepository(ref.watch(appDatabaseProvider)),
);

final StreamProviderFamily<List<ActivityCheck>, (String, String)>
activityChecksProvider = StreamProvider.autoDispose
    .family<List<ActivityCheck>, (String, String)>(
      (ref, key) =>
          ref.watch(activityChecksRepositoryProvider).watch(key.$1, key.$2),
    );

Map<String, Object?> _conditionProvenance(String field) => {
  'unit': switch (field) {
    'water_temperature' => 'K',
    'rain_duration_hours' => 'h',
    'preceding_hot_days' || 'warming_duration_days' => 'day',
    'day_length' => 's',
    'waterbody_mean_depth_m' ||
    'fishing_depth_m' ||
    'habitat_layer_depth_m' ||
    'local_measured_water_depth_m' => 'm',
    'sea_level_pressure' => 'Pa',
    'wind_speed' || 'current_speed' => 'm/s',
    'precipitation' => 'm',
    'dissolved_oxygen' => 'kg/m3',
    'fish_age_years' => 'year',
    _ => '1',
  },
  'source': switch (field) {
    'water_temperature' => 'user_reported_measurement',
    'rain_duration_hours' ||
    'preceding_hot_days' ||
    'water_temperature_trend' ||
    'water_temperature_change_24h' ||
    'rain_intensity' ||
    '_experience_history_kind' ||
    '_experience_history_audit' => 'fishing_experience_saved_forecast_history',
    'local_season' => 'extratropical_calendar_season',
    'waterbody_mean_depth_m' => 'waterbody_card_mean_depth',
    'time_sin' ||
    'time_cos' ||
    'season_sin' ||
    'season_cos' ||
    'calendar_month' ||
    'day_length' ||
    'solar_phase' ||
    'moon_illumination' => 'calendar_noaa_solar_meeus_lunar_approximation',
    _ => 'source_not_provided',
  },
};
