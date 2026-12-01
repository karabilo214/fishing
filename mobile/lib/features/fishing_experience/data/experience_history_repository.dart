import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_experience/domain/experience_events.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

typedef ExperienceHistoryQuery = ({
  String id,
  double? latitude,
  double? longitude,
  ForecastFacts? forecast,
  DateTime now,
  Map<String, Object?> policy,
});

/// Public environmental snapshots remain local and retain forecast provenance.
class ExperienceHistoryRepository {
  new(this.db);
  final AppDatabase db;
  final _inFlight = <String>{};

  static String key(String id, double? latitude, double? longitude) =>
      'fishing-experience-history/v1/$id/'
      '${latitude?.toStringAsFixed(2)}/${longitude?.toStringAsFixed(2)}';

  Stream<Map<String, Object?>> watch(ExperienceHistoryQuery query) {
    final cacheKey = key(query.id, query.latitude, query.longitude);
    return db
        .customSelect(
          'SELECT value FROM sync_state WHERE "key" = ?',
          variables: [Variable<String>(cacheKey)],
          readsFrom: {db.syncState},
        )
        .watch()
        .map((records) {
          unawaited(capture(query).onError<Object>((_, _) {}));
          final rows = records.isEmpty
              ? <Map<String, Object?>>[]
              : _decode(records.single.read<String>('value'));
          final events = ExperienceEvents.derive(
            rows: rows,
            now: query.now,
            policy: query.policy,
          );
          final facts = events['facts']! as Map<String, Object?>;
          final elapsed = rows
              .where(
                (r) => !DateTime.parse(r['end']! as String).isAfter(query.now),
              )
              .toList();
          final sourceIds = {
            for (final row in elapsed)
              ...((row['source_ids']! as List<Object?>).cast<String>()),
          }.toList()..sort();
          final issued = {
            for (final row in elapsed)
              if (row['issued_at'] is String) row['issued_at']! as String,
          }.toList()..sort();
          return {
            ...facts,
            '_experience_history_kind': 'saved_forecast_intervals',
            '_experience_history_audit': {
              ...events,
              'source_ids': sourceIds,
              'issued_at': issued,
              'elapsed_intervals': elapsed.length,
              'source_payload_sha256': sha256
                  .convert(utf8.encode(jsonEncode(elapsed)))
                  .toString(),
            }..remove('facts'),
          };
        });
  }

  static List<Map<String, Object?>> _decode(String raw) =>
      (jsonDecode(raw) as List<Object?>).cast<Map<String, Object?>>();

  Future<void> capture(ExperienceHistoryQuery query) async {
    final forecast = query.forecast;
    if (forecast == null ||
        forecast.updatedAt.isAfter(query.now.add(const Duration(minutes: 5)))) {
      return;
    }
    final cacheKey = key(query.id, query.latitude, query.longitude);
    if (!_inFlight.add(cacheKey)) return;
    try {
      final existing = await (db.select(
        db.syncState,
      )..where((r) => r.key.equals(cacheKey))).getSingleOrNull();
      final byEnd = <String, Map<String, Object?>>{};
      final cutoff = query.now.toUtc().subtract(const Duration(days: 14));
      for (final row
          in existing == null
              ? <Map<String, Object?>>[]
              : _decode(existing.value)) {
        if (DateTime.parse(row['end']! as String).isAfter(cutoff)) {
          byEnd[row['end']! as String] = row;
        }
      }
      // Store supplied forecasts now, and use them only after their interval
      // ends. Later forecasts cannot fill unknown past intervals.
      for (final hour in forecast.hours) {
        final start = hour.time.toUtc();
        final end = start.add(const Duration(hours: 1));
        if (start.minute != 0 ||
            start.second != 0 ||
            end.isBefore(cutoff) ||
            end.isAfter(query.now.add(const Duration(hours: 49))) ||
            start.isBefore(
              forecast.updatedAt.subtract(const Duration(hours: 1)),
            )) {
          continue;
        }
        final row = <String, Object?>{
          'end': end.toIso8601String(),
          'duration_seconds': 3600,
          'source_ids': [forecast.attribution],
          'source_kind': 'saved_forecast_interval',
          'issued_at': forecast.updatedAt.toUtc().toIso8601String(),
          if (hour.precipitationM != null)
            'precipitation_m': hour.precipitationM,
          if (hour.airTemperatureK != null)
            'air_temperature_k': hour.airTemperatureK,
        };
        final old = byEnd[row['end']];
        // Until an hour starts, a fresher forecast may improve it. Past hours
        // retain the previously known forecast, including its missing fields.
        if (old == null || start.isAfter(query.now)) {
          byEnd[row['end']! as String] = row;
        }
      }
      final ends = byEnd.keys.toList()..sort();
      final value = jsonEncode([for (final end in ends) byEnd[end]]);
      if (existing?.value == value) return;
      await db
          .into(db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(key: cacheKey, value: value),
          );
    } finally {
      _inFlight.remove(cacheKey);
    }
  }
}

final experienceHistoryRepositoryProvider =
    Provider<ExperienceHistoryRepository>(
      (ref) => ExperienceHistoryRepository(ref.watch(appDatabaseProvider)),
    );
final StreamProviderFamily<Map<String, Object?>, ExperienceHistoryQuery>
experienceHistoryProvider = StreamProvider.autoDispose
    .family<Map<String, Object?>, ExperienceHistoryQuery>(
      (ref, query) =>
          ref.watch(experienceHistoryRepositoryProvider).watch(query),
    );
