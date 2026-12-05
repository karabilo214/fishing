import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart'
    show basinEligibilityPolicy, readFreshwaterAnglingFish;
import 'package:fishtactix/features/bite_index/domain/activity_inputs.dart';
import 'package:fishtactix/features/bite_index/domain/activity_request.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/data/experience_history_repository.dart';
import 'package:fishtactix/features/fishing_experience/domain/experience_events.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_snapshot_builder.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/hydrology/domain/surface_temperature.dart';
import 'package:fishtactix/features/map/data/map_facts_providers.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

typedef _PreparedSuggestions = Future<FishingSpeciesSuggestions> Function();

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

/// A selected forecast location is separate from immutable session history.
class FishingForecastContext {
  const new({this.input, this.point});
  final FishingStartInput? input;
  final GridPoint? point;
  String? get waterbodyId => input?.waterbodyId;
}

/// Shares the existing model and assessment, without filling unknown inputs.
List<FishingSpeciesSuggestion> rankFishingSpecies(
  HybridBundle bundle,
  Iterable<({String name, String? family})> species,
  DateTime now,
  Map<String, Object?> facts,
) {
  final assessments = <String, HybridAssessment>{};
  for (final fish in species) {
    if (assessments.containsKey(fish.name)) continue;
    final assessment = bundle
        .modelFor(fish.name, family: fish.family)
        ?.assess(now, facts);
    if (assessment != null && (assessment.index?.isFinite ?? false)) {
      assessments[fish.name] = assessment;
    }
  }
  return _rankAssessments(assessments);
}

List<FishingSpeciesSuggestion> _rankAssessments(
  Map<String, HybridAssessment> assessments, {
  String? targetSpecies,
}) {
  final ranked =
      [
        for (final entry in assessments.entries)
          if (entry.value.index case final double index when index.isFinite)
            FishingSpeciesSuggestion(
              scientificName: entry.key,
              assessment: entry.value,
            ),
      ]..sort((a, b) {
        final targetOrder =
            (b.scientificName == targetSpecies ? 1 : 0) -
            (a.scientificName == targetSpecies ? 1 : 0);
        if (targetOrder != 0) return targetOrder;
        final order = b.index.compareTo(a.index);
        return order == 0
            ? a.scientificName.compareTo(b.scientificName)
            : order;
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

final StreamProviderFamily<String?, String> fishingTargetProvider =
    StreamProvider.autoDispose.family((ref, owner) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingSpeciesSuggestionsRepositoryProvider)
          .watchTarget(owner);
    });
// Explicit family arguments identify the owner-scoped session.
// ignore: specify_nonobvious_property_types
final fishingSpeciesSuggestionsProvider = StreamProvider.autoDispose
    .family<FishingSpeciesSuggestions?, FishingSessionKey>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      final bundle = ref.watch(hybridBundleProvider).value;
      final now = ref.watch(activityClockProvider).value;
      if (bundle == null || now == null) return Stream.value(null);
      final context = ref.watch(
        fishingForecastContextProvider(key).select((state) {
          final input = state.asData?.value?.input;
          return (waterbody: input?.waterbodyId, section: input?.section);
        }),
      );
      final section = context.section;
      if (context.waterbody case final String id) {
        // Keep section weather refresh active. The assessment stream reads
        // relevant weather writes directly from the database.
        ref.listen(
          waterbodyFactsProvider((
            id: id,
            section: section == null
                ? null
                : (latitude: section.latitude, longitude: section.longitude),
          )),
          (_, _) {},
        );
      }
      return ref
          .watch(fishingSpeciesSuggestionsRepositoryProvider)
          .watch(key.owner, key.id, bundle, now);
    });

// Explicit family arguments identify the owner-scoped session.
// ignore: specify_nonobvious_property_types
final fishingForecastContextProvider = StreamProvider.autoDispose
    .family<FishingForecastContext?, FishingSessionKey>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingSpeciesSuggestionsRepositoryProvider)
          .watchContext(key.owner, key.id);
    });

final StreamProviderFamily<TackleItem?, FishingSessionKey> fishingRigProvider =
    StreamProvider.autoDispose.family((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingSpeciesSuggestionsRepositoryProvider)
          .watchRig(key.owner, key.id);
    });

/// Source caches are read only; explicit forecast selection is local UI state.
class FishingSpeciesSuggestionsRepository {
  new(this.db, {required this.isOwner, required this.epoch});
  final AppDatabase db;
  final bool Function(String) isOwner;
  final int Function() epoch;
  bool _closed = false;
  void dispose() => _closed = true;

  static String contextKey(String owner, String id) =>
      'fishing-forecast-context/v1/$owner/$id';
  static String _targetKey(String owner) => 'fishing-target/v1/$owner';

  Future<bool> selectTarget(String owner, String scientificName) async {
    final target = freshwaterAnglingName(scientificName);
    if (target == null) return false;
    final captured = epoch();
    final generation = await _generation();
    return await db.transaction(() async {
      if (!await _allowed(owner, captured, generation)) return false;
      await db
          .into(db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(key: _targetKey(owner), value: target),
          );
      if (!await _allowed(owner, captured, generation)) {
        throw const FormatException('Fishing target owner changed.');
      }
      return true;
    });
  }

  Stream<String?> watchTarget(String owner) async* {
    final captured = epoch();
    final generation = await _generation();
    yield* (db.select(db.syncState)..where(
          (row) => row.key.isIn([
            _targetKey(owner),
            'account',
            'guest_mode',
            'session_ending',
            'session_generation',
          ]),
        ))
        .watch()
        .asyncMap((rows) async {
          if (!await _allowed(owner, captured, generation)) return null;
          final value = rows
              .where((row) => row.key == _targetKey(owner))
              .firstOrNull
              ?.value;
          return value == null ? null : freshwaterAnglingName(value);
        })
        .distinct();
  }

  Future<List<FishingEventRow>> _pointChanges(String owner, String id) =>
      (db.select(db.fishingEvents)
            ..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.sessionId.equals(id) &
                  r.type.equals(FishingEventType.pointChange.wire),
            )
            ..orderBy([
              (r) => OrderingTerm.asc(r.occurredAt),
              (r) => OrderingTerm.asc(r.localOrdinal),
              (r) => OrderingTerm.asc(r.id),
            ]))
          .get();

  String _pointRevision(List<FishingEventRow> rows) => jsonEncode([
    for (final row in rows)
      {'id': row.id, 'version': row.version, 'deleted': row.deleted},
  ]);

  Future<FishingSession?> _active(String owner, String id) async {
    final row =
        await (db.select(db.fishingSessions)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    if (row == null || row.status != 'active') return null;
    final session = FishingSession.fromJson(_object(jsonDecode(row.payload)));
    if (session.id != id ||
        session.ownerId != owner ||
        session.version != row.version ||
        session.status != row.status ||
        session.startedAt != row.startedAt ||
        session.endedAt != row.endedAt) {
      return null;
    }
    return session;
  }

  Future<FishingForecastContext> _context(
    String owner,
    String id,
    FishingStartInput initial,
  ) async {
    final changes = await _pointChanges(owner, id);
    final saved = await (db.select(
      db.syncState,
    )..where((r) => r.key.equals(contextKey(owner, id)))).getSingleOrNull();
    if (saved != null) {
      try {
        final data = _object(jsonDecode(saved.value));
        if (data['point_revision'] == _pointRevision(changes)) {
          final input = FishingStartInput.fromJson(_object(data['input']));
          return FishingForecastContext(
            input: input,
            point: input.section ?? input.point,
          );
        }
      } on Object {
        // A damaged view preference does not replace persisted history.
      }
    }
    final latest = changes.where((r) => !r.deleted).lastOrNull;
    if (latest != null) {
      final event = FishingSessionEvent.fromJson(
        _object(jsonDecode(latest.payload)),
      );
      if (event.id != latest.id ||
          event.ownerId != owner ||
          event.sessionId != id ||
          event.version != latest.version ||
          event.deleted != latest.deleted ||
          event.type != FishingEventType.pointChange) {
        throw const FormatException('Invalid current fishing point.');
      }
      // A point-change mark never inherits the previous waterbody.
      return FishingForecastContext(point: event.place.point);
    }
    return FishingForecastContext(
      input: initial,
      point: initial.section ?? initial.point,
    );
  }

  Future<bool> selectForecastContext(
    String owner,
    String id,
    FishingStartInput input, {
    bool Function()? selectionIsCurrent,
  }) async {
    bool selectionCurrent() => selectionIsCurrent?.call() ?? true;
    if (!selectionCurrent()) return false;
    if (input.waterbodyId == null || _closed || !isOwner(owner)) return false;
    final captured = epoch();
    try {
      final generation = await _generation();
      final revision = _pointRevision(await _pointChanges(owner, id));
      return await db.transaction(() async {
        if (!selectionCurrent() ||
            !await _allowed(owner, captured, generation) ||
            await _active(owner, id) == null ||
            revision != _pointRevision(await _pointChanges(owner, id))) {
          return false;
        }
        final selected = FishingStartInput(
          waterbodyId: input.waterbodyId,
          placeName: input.placeName,
          point: input.point,
          section: input.section,
        );
        await db
            .into(db.syncState)
            .insertOnConflictUpdate(
              SyncStateCompanion.insert(
                key: contextKey(owner, id),
                value: jsonEncode({
                  'input': selected.toJson(),
                  'point_revision': revision,
                }),
              ),
            );
        if (!selectionCurrent() ||
            !await _allowed(owner, captured, generation)) {
          throw const FormatException('Fishing selection changed.');
        }
        return true;
      });
    } on Object {
      return false;
    }
  }

  Stream<FishingForecastContext?> watchContext(String owner, String id) async* {
    if (_closed) {
      yield null;
      return;
    }
    final captured = epoch();
    final generation = await _generation();
    yield* _watchInputs(owner, id).asyncMap(
      (_) => db.transaction(() async {
        if (!await _allowed(owner, captured, generation)) return null;
        final session = await _active(owner, id);
        if (session == null) return null;
        final context = await _context(owner, id, session.input);
        return await _allowed(owner, captured, generation) ? context : null;
      }),
    );
  }

  Future<bool> selectRig(String owner, String id, String? rigId) async {
    final captured = epoch();
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        if (!await _allowed(owner, captured, generation) ||
            await _active(owner, id) == null ||
            (rigId != null && await _eligibleRig(owner, rigId) == null)) {
          return false;
        }
        final key = fishingRigKey(owner, id);
        if (rigId == null) {
          await (db.delete(
            db.syncState,
          )..where((row) => row.key.equals(key))).go();
        } else {
          await db
              .into(db.syncState)
              .insertOnConflictUpdate(
                SyncStateCompanion.insert(key: key, value: rigId),
              );
        }
        if (!await _allowed(owner, captured, generation)) {
          throw const FormatException('Fishing rig selection changed.');
        }
        return true;
      });
    } on Object {
      return false;
    }
  }

  Stream<TackleItem?> watchRig(String owner, String id) async* {
    final captured = epoch();
    final generation = await _generation();
    yield* db
        .customSelect(
          'SELECT 1',
          readsFrom: {db.fishingSessions, db.syncState, db.tackleItems},
        )
        .watch()
        .asyncMap(
          (_) => db.transaction(() async {
            if (!await _allowed(owner, captured, generation) ||
                await _active(owner, id) == null) {
              return null;
            }
            final rig = await _selectedRig(owner, id);
            return await _allowed(owner, captured, generation) ? rig : null;
          }),
        );
  }

  Future<TackleItem?> _selectedRig(String owner, String id) async {
    final row =
        await (db.select(db.syncState)
              ..where((row) => row.key.equals(fishingRigKey(owner, id))))
            .getSingleOrNull();
    return row == null ? null : await _eligibleRig(owner, row.value);
  }

  Future<TackleItem?> _eligibleRig(String owner, String id) async {
    final row =
        await (db.select(db.tackleItems)
              ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
            .getSingleOrNull();
    if (row == null) return null;
    try {
      final item = TackleItem.fromJson(_object(jsonDecode(row.payload)));
      return item.id == id && item.ownerId == owner && item.eligible
          ? item
          : null;
    } on Object {
      return null;
    }
  }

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
    yield* _watchInputs(
      owner,
      id,
      includeAssessment: true,
    ).asyncMap((_) => _read(owner, id, bundle, now, captured, generation));
  }

  Stream<String> _watchInputs(
    String owner,
    String id, {
    bool includeAssessment = false,
  }) {
    final assessment = includeAssessment
        ? '''
          UNION ALL
          SELECT 'rig', id, payload FROM tackle_items WHERE owner_id = ?1 AND
            id = (SELECT value FROM sync_state WHERE key = ?5)
          UNION ALL
          SELECT 'fish', waterbody_id, json_array(fetched_at, payload)
            FROM waterbody_fish_snapshots
            WHERE waterbody_id IN (SELECT id FROM bodies)
          UNION ALL
          SELECT 'waterbody', id,
            json_array(details, depths, weather, weather_fetched_at)
            FROM waterbody_cards WHERE id IN (SELECT id FROM bodies)
          UNION ALL
          SELECT 'weather', kind,
            json_array(latitude, longitude, fetched_at, payload)
            FROM weather_snapshots WHERE kind = 'forecast'
              OR kind LIKE 'river-weather/%' OR kind LIKE ?6
          UNION ALL
          SELECT 'assessment-state', key, value FROM sync_state
            WHERE key IN (?5, ?8) OR key LIKE ?7
              OR key LIKE 'fishing-experience-history/v1/%'
          '''
        : '';
    return db
        .customSelect(
          '''
          WITH session AS (
            SELECT * FROM fishing_sessions WHERE owner_id = ?1 AND id = ?2
          ), bodies(id) AS (
            SELECT json_extract(
              CASE WHEN json_valid(payload) THEN payload END,
              '\$.input.waterbody_id'
            ) FROM session
            UNION
            SELECT json_extract(
              CASE WHEN json_valid(value) THEN value END,
              '\$.input.waterbody_id'
            ) FROM sync_state WHERE key = ?3
          )
          SELECT 'session' AS source, id,
            json_array(status, version, started_at, ended_at, payload) AS value
            FROM session
          UNION ALL
          SELECT 'point', id,
            json_array(version, deleted, occurred_at, local_ordinal, payload)
            FROM fishing_events WHERE owner_id = ?1 AND session_id = ?2
              AND type = ?4
          UNION ALL
          SELECT 'state', key, value FROM sync_state WHERE key IN (
            ?3, 'account', 'guest_mode', 'session_ending', 'session_generation'
          )
          $assessment
          ORDER BY source, id
          ''',
          variables: [
            Variable.withString(owner),
            Variable.withString(id),
            Variable.withString(contextKey(owner, id)),
            Variable.withString(FishingEventType.pointChange.wire),
            if (includeAssessment) ...[
              Variable.withString(fishingRigKey(owner, id)),
              Variable.withString('${ActivityWeatherRepository.prefix}%'),
              Variable.withString('${SurfaceTemperatureRepository.prefix}%'),
              Variable.withString(_targetKey(owner)),
            ],
          ],
          readsFrom: {
            db.fishingSessions,
            db.fishingEvents,
            db.syncState,
            if (includeAssessment) ...{
              db.waterbodyFishSnapshots,
              db.tackleItems,
              db.waterbodyCards,
              db.weatherSnapshots,
            },
          },
        )
        .watch()
        .map((rows) => jsonEncode([for (final row in rows) row.data]))
        .distinct();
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
    final prepare = await db.transaction<_PreparedSuggestions?>(() async {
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
        final context = await _context(owner, id, session.input);
        final input = context.input;
        final body = input?.waterbodyId;
        _PreparedSuggestions unavailable(String reason) =>
            () async => FishingSpeciesSuggestions(
              assessedAt: now,
              waterbodyId: body,
              items: [],
              unavailableReason: reason,
            );
        if (body == null || input == null) {
          return unavailable('waterbody_unknown');
        }
        final card = await (db.select(
          db.waterbodyCards,
        )..where((r) => r.id.equals(body))).getSingleOrNull();
        WaterbodyDetails? details;
        if (card?.details != null) {
          final raw = _object(jsonDecode(card!.details!));
          if (raw.containsKey('id') && raw['id'] != body) {
            return unavailable('invalid_waterbody_cache');
          }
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
        final local = readFreshwaterAnglingFish(fish['species']);
        final regional = local.isEmpty;
        final species =
            regional && fish['basin_policy'] == basinEligibilityPolicy
            ? readFreshwaterAnglingFish(fish['basin_species'])
            : local;
        if (species.isEmpty) return unavailable('local_species_unknown');
        final snapshot = await FishingSnapshotBuilder(db)
            .capture(owner, input, now.toUtc());
        final savedWeather = snapshot.sections['weather'];
        final rawForecast = savedWeather?.data?['forecast'];
        final cachedAt = savedWeather?.cachedAt;
        var forecast =
            rawForecast is Map<String, Object?> &&
                cachedAt != null &&
                ActivityWeatherRepository.isFresh(cachedAt, now)
            ? ForecastFacts.fromJson(rawForecast)
            : null;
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
            ActivityWeatherRepository.isFresh(weather.fetchedAt, now) &&
            (forecast == null || weather.fetchedAt.isAfter(cachedAt!))) {
          final raw = _object(jsonDecode(weather.payload));
          final location = raw['location'];
          if (location is Map<String, Object?> &&
              location['latitude'] == point.latitude &&
              location['longitude'] == point.longitude) {
            forecast = ForecastFacts.fromJson(raw);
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
        final state =
            await (db.select(db.syncState)..where(
                  (r) =>
                      r.key.isIn([thermalKey, historyKey, _targetKey(owner)]),
                ))
                .get();
        final values = {for (final r in state) r.key: r.value};
        final target =
            values[_targetKey(owner)] ??
            session.input.targetSpecies?.scientificName;
        SurfaceTemperature? temperature;
        final saved = values[thermalKey];
        if (saved != null) {
          final raw = _object(jsonDecode(saved));
          temperature = SurfaceTemperature.fromJson(
            _object(raw['data']),
            DateTime.parse(raw['fetched_at']! as String),
          );
        }
        final rig = await _selectedRig(owner, id);
        final facts = activityForecastInputs(
          now,
          latitude: point.latitude,
          longitude: point.longitude,
          waterTemperatureK: temperature?.valueAt(now),
          meanDepthM: input.section == null && card != null
              ? WaterbodyDepths.fromJson(_object(jsonDecode(card.depths)))
                    .meanDepthM
              : null,
          waterTemperatureLayer: temperature?.json['layer'] as String?,
          forecast: forecast,
          workingDepth: rig?.workingDepth,
        );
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
        final request = ActivityRequest(body, now, facts, [
          for (final fish in species)
            (name: fish.scientificName, family: fish.family),
        ]);
        return () async {
          final items = _rankAssessments(
            await bundle.assess(request),
            targetSpecies: target,
          );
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
        };
      } on Object {
        return null;
      }
    });
    if (prepare == null || !await _allowed(owner, captured, generation)) {
      return null;
    }
    try {
      final result = await prepare();
      return await _allowed(owner, captured, generation) ? result : null;
    } on Object {
      return null;
    }
  }
}

Map<String, Object?> _object(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Invalid local index cache.');
  }
  return value;
}
