import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/activity_worker.dart';
import 'package:fishtactix/features/bite_index/domain/activity_request.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_bundle.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:uuid/uuid.dart';

export 'package:fishtactix/features/bite_index/domain/hybrid_bundle.dart';

final hybridBundleProvider = FutureProvider<HybridBundle>((ref) async {
  final files = await Future.wait([
    rootBundle.loadString('assets/models/activity_runtime.json', cache: false),
    rootBundle.loadString(
      'assets/models/fishing_experience.json',
      cache: false,
    ),
  ]);
  if (!ref.mounted) {
    throw StateError('Activity bundle provider disposed');
  }
  final worker = ActivityWorker();
  ref.onDispose(worker.close);
  final bundle = await worker.start(files[0], files[1]);
  return bundle..evaluateInBackground = worker.assess;
});

final FutureProviderFamily<
  Map<String, HybridAssessment>,
  (HybridBundle, ActivityRequest)
>
_activityAssessmentsProvider = FutureProvider.autoDispose
    .family<Map<String, HybridAssessment>, (HybridBundle, ActivityRequest)>(
      (ref, key) => key.$1.assess(key.$2),
    );

AsyncValue<Map<String, HybridAssessment>> watchActivityAssessments(
  WidgetRef ref,
  HybridBundle bundle,
  ActivityRequest request,
) => bundle.evaluateInBackground == null
    ? AsyncData(bundle.assessLocally(request))
    : ref.watch(_activityAssessmentsProvider((bundle, request)));

final StreamProvider<DateTime> activityClockProvider =
    StreamProvider.autoDispose<DateTime>((ref) async* {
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
              'layer_selection': 'working-depth/v1',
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
              if (prediction.assessedTemperatureK != null)
                'assessed_temperature_k': prediction.assessedTemperatureK,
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
    'working_depth_m' ||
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
    'working_depth_m' => 'selected_tackle_working_depth',
    'time_sin' ||
    'time_cos' ||
    'season_sin' ||
    'season_cos' ||
    'calendar_month' ||
    'day_length' ||
    'solar_phase' ||
    'verified_solar_phase' ||
    'moon_illuminated_fraction' ||
    'moon_illumination' => 'calendar_noaa_solar_meeus_lunar_approximation',
    _ => 'source_not_provided',
  },
};
