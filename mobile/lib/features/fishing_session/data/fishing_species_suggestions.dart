import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart'
    show basinEligibilityPolicy;
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/data/experience_history_repository.dart';
import 'package:fishtactix/features/fishing_experience/domain/experience_context.dart';
import 'package:fishtactix/features/fishing_experience/domain/experience_events.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_snapshot_builder.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/hydrology/domain/surface_temperature.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class FishingSpeciesSuggestion {
  const new({required this.scientificName, required this.assessment});
  final String scientificName;
  final HybridAssessment assessment;
  double get index => assessment.index!;
}

class FishingSpeciesSuggestions {
  new({
    required this.assessedAt,
    required List<FishingSpeciesSuggestion> items,
    this.waterbodyId,
    this.unavailableReason,
    this.regional = false,
    this.geographyScope,
    this.contextName,
  }) : items = List.unmodifiable(items);
  final DateTime assessedAt;
  final String? waterbodyId;
  final String? unavailableReason;
  final List<FishingSpeciesSuggestion> items;
  final bool regional;
  final String? geographyScope;
  final String? contextName;
}

/// Shares the existing model and assessment, without filling unknown inputs.
List<FishingSpeciesSuggestion> rankFishingSpecies(
  HybridBundle bundle,
  Iterable<({String name, String? family})> species,
  DateTime now,
  Map<String, Object?> facts,
) {
  final byName = <String, FishingSpeciesSuggestion>{};
  for (final fish in species) {
    if (byName.containsKey(fish.name)) continue;
    final assessment = bundle
        .modelFor(fish.name, family: fish.family)
        ?.assess(now, facts);
    final index = assessment?.index;
    if (assessment != null && index != null && index.isFinite) {
      byName[fish.name] = FishingSpeciesSuggestion(
        scientificName: fish.name,
        assessment: assessment,
      );
    }
  }
  final ranked = byName.values.toList()
    ..sort((a, b) {
      final order = b.index.compareTo(a.index);
      return order == 0 ? a.scientificName.compareTo(b.scientificName) : order;
    });
  return List.unmodifiable(ranked.take(5));
}

final fishingSpeciesSuggestionsRepositoryProvider =
    Provider<FishingSpeciesSuggestionsRepository>((ref) {
      final repository = FishingSpeciesSuggestionsRepository(
        ref.watch(appDatabaseProvider),
        isOwner: (owner) =>
            ref.read(mediaOwnerContextProvider).ownerId == owner,
        epoch: () => ref.read(mediaOwnerContextProvider).sessionEpoch,
      );
      ref.onDispose(repository.dispose);
      return repository;
    });
// Explicit family arguments identify the owner-scoped session.
// ignore: specify_nonobvious_property_types
final fishingSpeciesSuggestionsProvider = StreamProvider.autoDispose
    .family<FishingSpeciesSuggestions?, FishingSessionKey>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      final bundle = ref.watch(hybridBundleProvider).value;
      final now = ref.watch(activityClockProvider).value;
      if (bundle == null || now == null) return Stream.value(null);
      return ref
          .watch(fishingSpeciesSuggestionsRepositoryProvider)
          .watch(key.owner, key.id, bundle, now);
    });

/// No API client, refresh-capable providers, or writes are used here.
class FishingSpeciesSuggestionsRepository {
  new(this.db, {required this.isOwner, required this.epoch});
  final AppDatabase db;
  final bool Function(String) isOwner;
  final int Function() epoch;
  bool _closed = false;
  void dispose() => _closed = true;

  Stream<FishingSpeciesSuggestions?> watch(
    String owner,
    String id,
    HybridBundle bundle,
    DateTime now,
  ) async* {
    if (_closed) {
      yield null;
      return;
    }
    final captured = epoch();
    final generation = await _generation();
    if (_closed) {
      yield null;
      return;
    }
    yield* db
        .customSelect(
          'SELECT 1 AS fishing_species_suggestions WHERE ? = ?',
          variables: [Variable<String>(owner), Variable<String>(owner)],
          readsFrom: {
            db.fishingSessions,
            db.waterbodyFishSnapshots,
            db.waterbodyCards,
            db.weatherSnapshots,
            db.syncState,
          },
        )
        .watch()
        .asyncMap((_) => _read(owner, id, bundle, now, captured, generation));
  }

  Future<String?> _generation() =>
      (db.select(db.syncState)
            ..where((r) => r.key.equals('session_generation')))
          .map((r) => r.value)
          .getSingleOrNull();
  Future<FishingSpeciesSuggestions?> read(
    String owner,
    String id,
    HybridBundle bundle,
    DateTime now,
  ) async {
    if (_closed) return null;
    final captured = epoch();
    final generation = await _generation();
    return await _read(owner, id, bundle, now, captured, generation);
  }

  Future<bool> _allowed(String owner, int captured, String? generation) async {
    if (_closed || captured != epoch() || !isOwner(owner)) return false;
    final rows =
        await (db.select(db.syncState)..where(
              (r) => r.key.isIn([
                'account',
                'guest_mode',
                'session_ending',
                'session_generation',
              ]),
            ))
            .get();
    final state = {for (final row in rows) row.key: row.value};
    if (_closed ||
        captured != epoch() ||
        !isOwner(owner) ||
        state.containsKey('session_ending') ||
        state['session_generation'] != generation) {
      return false;
    }
    if (owner == 'guest') {
      return state['account'] == null && state['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(state['account'] ?? 'null');
      return account is Map<String, Object?> && account['id'] == owner;
    } on FormatException {
      return false;
    }
  }

  Future<FishingSpeciesSuggestions?> _read(
    String owner,
    String id,
    HybridBundle bundle,
    DateTime now,
    int captured,
    String? generation,
  ) async {
    final result = await db.transaction(() async {
      try {
        if (!await _allowed(owner, captured, generation)) return null;
        final row =
            await (db.select(db.fishingSessions)
                  ..where((r) => r.id.equals(id) & r.ownerId.equals(owner)))
                .getSingleOrNull();
        if (row == null || row.status != 'active') return null;
        final session = FishingSession.fromJson(
          _object(jsonDecode(row.payload)),
        );
        if (session.id != id ||
            session.ownerId != owner ||
            session.version != row.version ||
            session.status != row.status ||
            session.startedAt != row.startedAt ||
            session.endedAt != row.endedAt) {
          return null;
        }
        final input = session.input;
        final body = input.waterbodyId;
        FishingSpeciesSuggestions unavailable(String reason) =>
            FishingSpeciesSuggestions(
              assessedAt: now,
              waterbodyId: body,
              items: [],
              unavailableReason: reason,
            );
        if (body == null) return unavailable('waterbody_unknown');
        final card = await (db.select(
          db.waterbodyCards,
        )..where((r) => r.id.equals(body))).getSingleOrNull();
        WaterbodyDetails? details;
        if (card?.details != null) {
          final raw = _object(jsonDecode(card!.details!));
          if (raw['id'] != body) return unavailable('invalid_waterbody_cache');
          details = WaterbodyDetails.fromJson(raw);
        }
        final point =
            input.section ??
            input.point ??
            (details == null
                ? null
                : GridPoint.rounded(
                    details.centroidLatitude,
                    details.centroidLongitude,
                  ));
        if (point == null) return unavailable('location_unknown');
        final fishRow = await (db.select(
          db.waterbodyFishSnapshots,
        )..where((r) => r.waterbodyId.equals(body))).getSingleOrNull();
        if (fishRow == null || fishRow.fetchedAt.isAfter(now)) {
          return unavailable('species_not_cached');
        }
        final fish = _object(jsonDecode(fishRow.payload));
        if (fish.containsKey('waterbody_id') && fish['waterbody_id'] != body) {
          return unavailable('invalid_species_cache');
        }
        // Regional candidates are not evidence of presence in this waterbody.
        final local = fish['species'] as List<Object?>? ?? [];
        final regional = local.isEmpty;
        final candidates =
            regional && fish['basin_policy'] == basinEligibilityPolicy
            ? fish['basin_species'] as List<Object?>? ?? []
            : local;
        final species = <({String name, String? family})>[
          for (final item in candidates)
            if (item is Map<String, Object?> &&
                item['scientific_name'] is String)
              (
                name: item['scientific_name']! as String,
                family: item['family'] as String?,
              ),
        ];
        if (species.isEmpty) return unavailable('local_species_unknown');
        final snapshot = await FishingSnapshotBuilder(db)
            .capture(owner, input, now.toUtc());
        final rawForecast = snapshot.sections['weather']?.data?['forecast'];
        var forecast = rawForecast is Map<String, Object?>
            ? ForecastFacts.fromJson(rawForecast)
            : null;
        if (forecast == null) {
          final weather =
              await (db.select(db.weatherSnapshots)..where(
                    (r) =>
                        r.kind.equals(
                          '${ActivityWeatherRepository.prefix}${point.latitude}/${point.longitude}',
                        ) &
                        r.latitude.equals(point.latitude) &
                        r.longitude.equals(point.longitude),
                  ))
                  .getSingleOrNull();
          if (weather != null &&
              !weather.fetchedAt.isAfter(now) &&
              now.difference(weather.fetchedAt) <= const Duration(hours: 1)) {
            final raw = _object(jsonDecode(weather.payload));
            final location = raw['location'];
            if (location is Map<String, Object?> &&
                location['latitude'] == point.latitude &&
                location['longitude'] == point.longitude) {
              forecast = ForecastFacts.fromJson(raw);
            }
          }
        }
        final thermalKey = input.section == null
            ? '${SurfaceTemperatureRepository.prefix}$body'
            : '${SurfaceTemperatureRepository.prefix}river/v1/$body/${point.latitude.toStringAsFixed(2)}/${point.longitude.toStringAsFixed(2)}';
        final historyKey = ExperienceHistoryRepository.key(
          body,
          point.latitude,
          point.longitude,
        );
        final state = await (db.select(
          db.syncState,
        )..where((r) => r.key.isIn([thermalKey, historyKey]))).get();
        final values = {for (final r in state) r.key: r.value};
        SurfaceTemperature? temperature;
        final saved = values[thermalKey];
        if (saved != null) {
          final raw = _object(jsonDecode(saved));
          temperature = SurfaceTemperature.fromJson(
            _object(raw['data']),
            DateTime.parse(raw['fetched_at']! as String),
          );
        }
        final facts = currentActivityFacts(
          now,
          latitude: point.latitude,
          longitude: point.longitude,
          waterTemperatureK: temperature?.valueAt(now),
          meanDepthM: input.section == null && card != null
              ? WaterbodyDepths.fromJson(_object(jsonDecode(card.depths)))
                    .meanDepthM
              : null,
          environment: {
            ...activityWeatherFacts(forecast, now),
            'water_temperature_layer': temperature?.json['layer'],
          },
        )..addAll(experienceContext(now, point.latitude));
        final engine = bundle.experience;
        final history =
            values[ExperienceHistoryRepository.key(
              body,
              point.latitude,
              point.longitude,
            )];
        if (engine != null && forecast != null) {
          final derived = ExperienceEvents.derive(
            rows: history == null
                ? []
                : (jsonDecode(history) as List<Object?>).map(_object).toList(),
            now: now,
            policy: _object(engine.json['engineering_thresholds']),
          );
          facts.addAll(_object(derived['facts']));
          facts['_experience_history_kind'] = 'saved_forecast_intervals';
          facts['_experience_history_audit'] = {...derived}..remove('facts');
        }
        final items = rankFishingSpecies(bundle, species, now, facts);
        if (!await _allowed(owner, captured, generation)) return null;
        return FishingSpeciesSuggestions(
          assessedAt: now,
          waterbodyId: body,
          items: items,
          regional: regional,
          geographyScope: fish['geography'] is Map<String, Object?>
              ? _object(fish['geography'])['scope'] as String?
              : null,
          contextName:
              fish['geography'] is Map<String, Object?> &&
                  _object(fish['geography'])['scope'] == 'river_context'
              ? _object(fish['geography'])['river_name'] as String?
              : fish['basin'] is Map<String, Object?>
              ? _object(fish['basin'])['name'] as String?
              : null,
          unavailableReason: items.isEmpty ? 'index_unknown' : null,
        );
      } on Object {
        return null;
      }
    });
    return await _allowed(owner, captured, generation) ? result : null;
  }
}

Map<String, Object?> _object(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Invalid local index cache.');
  }
  return value;
}
