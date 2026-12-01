import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:uuid/uuid.dart';

class HybridBundle {
  new(String content)
    : version = sha256.convert(utf8.encode(content)).toString(),
      json = jsonDecode(content) as Map<String, Object?> {
    if (json['format'] != 'experimental-hybrid-mobile/v1' ||
        json['experimental'] != true) {
      throw const FormatException('Unsupported hybrid activity package');
    }
  }

  final String version;
  final Map<String, Object?> json;
  List<HybridActivityModel> get models => (json['models']! as List<Object?>)
      .map((m) => HybridActivityModel(m! as Map<String, Object?>))
      .toList();
  List<Map<String, Object?>> validation(String cohort) =>
      (json['validation']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .where((v) => v['cohort'] == cohort)
          .toList();
}

final hybridBundleProvider = FutureProvider<HybridBundle>(
  (ref) async => HybridBundle(
    await rootBundle.loadString('assets/models/hybrid_activity.json'),
  ),
);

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
              'provenance': {
                for (final field in inputs.keys)
                  field: {
                    'unit': field == 'water_temperature'
                        ? 'K'
                        : field == 'day_length'
                        ? 's'
                        : '1',
                    'source': field == 'water_temperature'
                        ? 'user_reported_measurement'
                        : 'calendar_noaa_solar_meeus_lunar_approximation',
                  },
              },
            }),
            prediction: jsonEncode({
              'index': prediction.index,
              'scores': prediction.scores,
              'branches': prediction.branchIndices,
              'known': prediction.known,
              'missing': prediction.missing,
              'outside': prediction.outside,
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
