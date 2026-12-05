import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/data/experience_history_repository.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_snapshot_builder.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_handler.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';

import '../weather/weather_fixtures.dart';

const body = '10000000-0000-4000-8000-000000000001';
const species = [
  'Abramis brama',
  'Coregonus albula',
  'Esox lucius',
  'Gymnocephalus cernua',
  'Lota lota',
  'Perca fluviatilis',
  'Rutilus rutilus',
  'Sander lucioperca',
];
void main() {
  late AppDatabase db;
  late FishingSessionRepository sessions;
  late FishingSpeciesSuggestionsRepository suggestions;
  late HybridBundle bundle;
  late DateTime now;
  late String? owner;
  late int epoch;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 6, 1, 12);
    owner = 'guest';
    epoch = 1;
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    sessions = FishingSessionRepository(
      db,
      isOwner: (o) => owner == o,
      epoch: () => epoch,
      clock: () => now,
    );
    suggestions = FishingSpeciesSuggestionsRepository(
      db,
      isOwner: (o) => owner == o,
      epoch: () => epoch,
    );
    bundle = HybridBundle(
      File('assets/models/hybrid_activity.json').readAsStringSync(),
    );
  });
  tearDown(() async {
    suggestions.dispose();
    sessions.dispose();
    await db.close();
  });
  Future<String> start({String? id = body, GridPoint? point}) async =>
      (await sessions.startOrResume(
        'guest',
        FishingStartInput(
          placeName: 'Synthetic place',
          waterbodyId: id,
          point: point,
        ),
      ))!.session.id;
  Future<void> cache({
    List<String> local = species,
    List<String> regional = const [],
    String id = body,
  }) async {
    await db
        .into(db.waterbodyFishSnapshots)
        .insertOnConflictUpdate(
          WaterbodyFishSnapshotsCompanion.insert(
            waterbodyId: id,
            fetchedAt: now,
            payload: jsonEncode({
              'status': 'available',
              'species': [
                for (final name in local) {'scientific_name': name},
              ],
              'basin_policy': 'inland-geography/v1',
              'basin_species': [
                for (final name in regional) {'scientific_name': name},
              ],
              'geography': {'scope': 'river_context'},
              'basin': {'name': 'Synthetic basin'},
            }),
          ),
        );
  }

  test(
    'remembers the selected fish for its owner and ranks it first',
    () async {
      final id = await start(point: GridPoint.rounded(64.2, 26));
      await cache();
      expect(
        await suggestions.selectTarget('guest', 'Rutilus rutilus'),
        isTrue,
      );
      expect(await suggestions.watchTarget('guest').first, 'Rutilus rutilus');
      expect(await suggestions.watchTarget('another-owner').first, isNull);
      final ranked = await suggestions.read('guest', id, bundle, now);
      expect(ranked?.items.first.scientificName, 'Rutilus rutilus');
      expect(await suggestions.selectTarget('guest', 'Esox lucius'), isTrue);
      expect(await suggestions.watchTarget('guest').first, 'Esox lucius');
    },
  );

  test('selects only an eligible rig owned by the active session', () async {
    const rigId = '10000000-0000-4000-8000-000000000071';
    final id = await start();
    final payload = {
      'id': rigId,
      'owner_id': 'guest',
      'category': 'rigs',
      'name': 'Working rig',
      'working_depth_m': {'min': 1.5, 'max': 4.25},
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    };
    Future<void> store(Map<String, Object?> data) => db
        .into(db.tackleItems)
        .insertOnConflictUpdate(
          TackleItemsCompanion.insert(
            ownerId: 'guest',
            id: rigId,
            payload: jsonEncode(data),
            updatedAt: now,
          ),
        );
    expect(await suggestions.selectRig('guest', id, rigId), isFalse);
    await store(payload);
    expect(await suggestions.selectRig('guest', id, rigId), isTrue);
    expect((await suggestions.watchRig('guest', id).first)?.workingDepth, (
      minM: 1.5,
      maxM: 4.25,
    ));
    expect(await suggestions.selectRig('different-owner', id, rigId), isFalse);
    expect(
      await suggestions.selectRig('guest', 'different-session', rigId),
      isFalse,
    );
    await store({...payload, 'archived': true});
    expect(await suggestions.watchRig('guest', id).first, isNull);
    expect(await suggestions.selectRig('guest', id, null), isTrue);
    await store(payload);
    expect(await suggestions.watchRig('guest', id).first, isNull);
  });

  test(
    'photo-only fishing accepts a later explicit waterbody selection',
    () async {
      const id = '20000000-0000-4000-8000-000000000001';
      final input = FishingStartInput(photoContext: true);
      final snapshot = await FishingSnapshotBuilder(db)
          .capture('guest', input, now);
      final session = FishingSession(
        id: id,
        ownerId: 'guest',
        version: 1,
        startedAt: now,
        input: input,
        initialSnapshot: snapshot,
      );
      await installFishingWire(db, 'guest', fishingSessionEntity, id, {
        'session': session.toJson(),
        'completion_evidence': null,
      });
      final before = await (db.select(
        db.fishingSessions,
      )..where((row) => row.id.equals(id))).getSingle();
      await cache();
      expect(
        await suggestions.selectForecastContext(
          'guest',
          id,
          FishingStartInput(
            waterbodyId: body,
            placeName: 'Chosen lake',
            point: const GridPoint(61.2, 24.2),
          ),
        ),
        isTrue,
      );
      final context = await suggestions.watchContext('guest', id).first;
      expect(context!.waterbodyId, body);
      expect(context.input!.placeName, 'Chosen lake');
      expect(
        (await suggestions.read('guest', id, bundle, now))!.waterbodyId,
        body,
      );
      expect(
        (await (db.select(
          db.fishingSessions,
        )..where((row) => row.id.equals(id))).getSingle()).payload,
        before.payload,
      );
    },
  );
  test(
    'restored session reads legacy keyed card metadata with the real model',
    () async {
      await db
          .into(db.waterbodyCards)
          .insert(
            WaterbodyCardsCompanion.insert(
              id: body,
              name: const Value('Synthetic lake'),
              outline: '{}',
              minLatitude: 61,
              minLongitude: 24,
              maxLatitude: 62,
              maxLongitude: 25,
              depths: jsonEncode({
                'mode': 'C',
                'datasets': <Object?>[],
                'zones': {'type': 'FeatureCollection', 'features': <Object?>[]},
              }),
              details: Value(
                jsonEncode({
                  'kind': 'lake',
                  'centroid': {'latitude': 61.2, 'longitude': 24.2},
                }),
              ),
              fetchedAt: now,
              viewedAt: now,
            ),
          );
      await cache();
      final id = await start(point: GridPoint.rounded(61.2, 24.2));
      sessions.dispose();
      sessions = FishingSessionRepository(
        db,
        isOwner: (o) => owner == o,
        epoch: () => epoch,
        clock: () => now,
      );
      suggestions.dispose();
      suggestions = FishingSpeciesSuggestionsRepository(
        db,
        isOwner: (o) => owner == o,
        epoch: () => epoch,
      );
      final restored = await sessions.watchActive('guest').first;
      expect(restored!.input.waterbodyId, body);
      final actual = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
        experience: FishingExperienceEngine(
          File('assets/models/fishing_experience.json').readAsStringSync(),
        ),
      );
      final result = await suggestions.read('guest', id, actual, now);
      expect(result!.waterbodyId, body);
      expect(result.items, isNotEmpty);
      expect(result.unavailableReason, isNull);
    },
  );

  test(
    'explicit forecast context survives reopening without rewriting history',
    () async {
      final id = await start(id: null);
      await cache();
      final before = await (db.select(
        db.fishingSessions,
      )..where((r) => r.id.equals(id))).getSingle();
      final selected = FishingStartInput(
        waterbodyId: body,
        point: GridPoint.rounded(61.2, 24.2),
      );
      expect(
        await suggestions.selectForecastContext('guest', id, selected),
        isTrue,
      );
      final resumed = await sessions.startOrResume('guest', selected);
      expect(resumed!.created, isFalse);
      expect(resumed.session.input.waterbodyId, isNull);
      suggestions.dispose();
      suggestions = FishingSpeciesSuggestionsRepository(
        db,
        isOwner: (o) => owner == o,
        epoch: () => epoch,
      );
      final current = await suggestions.watchContext('guest', id).first;
      expect(current!.waterbodyId, body);
      final result = await suggestions.read('guest', id, bundle, now);
      expect(result!.items, hasLength(5));
      expect(result.waterbodyId, body);
      final after = await (db.select(
        db.fishingSessions,
      )..where((r) => r.id.equals(id))).getSingle();
      expect(after.payload, before.payload);
      expect(after.version, before.version);
      expect(await suggestions.read('another-owner', id, bundle, now), isNull);
    },
  );

  test('new point invalidates the earlier forecast selection '
      'until explicit choice', () async {
    final id = await start(point: GridPoint.rounded(61.2, 24.2));
    await cache();
    final selected = FishingStartInput(
      waterbodyId: body,
      point: GridPoint.rounded(61.2, 24.2),
    );
    expect(
      await suggestions.selectForecastContext('guest', id, selected),
      isTrue,
    );
    now = now.add(const Duration(minutes: 1));
    expect(
      await sessions.changePoint(
        'guest',
        id,
        eventId: '20000000-0000-4000-8000-000000000001',
        point: GridPoint.rounded(61.3, 24.3),
      ),
      isNotNull,
    );
    final unknown = await suggestions.watchContext('guest', id).first;
    expect(unknown!.waterbodyId, isNull);
    expect(unknown.point, GridPoint.rounded(61.3, 24.3));
    expect(
      (await suggestions.read('guest', id, bundle, now))!.unavailableReason,
      'waterbody_unknown',
    );
    expect(
      await suggestions.selectForecastContext(
        'guest',
        id,
        FishingStartInput(
          waterbodyId: body,
          point: GridPoint.rounded(61.3, 24.3),
        ),
      ),
      isTrue,
    );
    expect(
      (await suggestions.read('guest', id, bundle, now))!.items,
      hasLength(5),
    );
  });

  test(
    'a replaced map selection cannot publish its pending forecast context',
    () async {
      final id = await start(id: null);
      var current = true;
      final pending = suggestions.selectForecastContext(
        'guest',
        id,
        FishingStartInput(waterbodyId: body, point: GridPoint.rounded(61, 24)),
        selectionIsCurrent: () => current,
      );
      current = false;
      expect(await pending, isFalse);
      final saved =
          await (db.select(db.syncState)..where(
                (r) => r.key.equals(
                  FishingSpeciesSuggestionsRepository.contextKey('guest', id),
                ),
              ))
              .getSingleOrNull();
      expect(saved, isNull);
    },
  );

  test(
    'selection revoked after writing rolls back its private context',
    () async {
      final id = await start(id: null);
      var checks = 0;
      expect(
        await suggestions.selectForecastContext(
          'guest',
          id,
          FishingStartInput(
            waterbodyId: body,
            point: GridPoint.rounded(61, 24),
          ),
          selectionIsCurrent: () => ++checks < 3,
        ),
        isFalse,
      );
      final saved =
          await (db.select(db.syncState)..where(
                (r) => r.key.equals(
                  FishingSpeciesSuggestionsRepository.contextKey('guest', id),
                ),
              ))
              .getSingleOrNull();
      expect(saved, isNull);
    },
  );

  test('ranking matches existing assessments, sorted and limited', () {
    final facts = currentActivityFacts(now, latitude: 64.2, meanDepthM: 8);
    final result = rankFishingSpecies(
      bundle,
      [for (final name in species.reversed) (name: name, family: null)],
      now,
      facts,
    );
    final expected =
        [
          for (final name in species)
            (
              name: name,
              index: bundle.modelFor(name)!.assess(now, facts).index!,
            ),
        ]..sort((a, b) {
          final order = b.index.compareTo(a.index);
          return order == 0 ? a.name.compareTo(b.name) : order;
        });
    expect(
      result.map((r) => r.scientificName),
      expected.take(5).map((r) => r.name),
    );
    expect(result.map((r) => r.index), expected.take(5).map((r) => r.index));
    expect(
      rankFishingSpecies(
        bundle,
        [(name: species.first, family: null)],
        now,
        {},
      ),
      isEmpty,
    );
  });
  test(
    'reads exact body only, local scope, no API or refresh service dependency',
    () async {
      final id = await start(point: GridPoint.rounded(64.2, 26));
      await cache();
      await cache(
        local: ['FOREIGN SPECIES'],
        id: '10000000-0000-4000-8000-000000000002',
      );
      final before = await db.select(db.syncState).get();
      var httpCalls = 0;
      final result = await HttpOverrides.runZoned(
        () => suggestions.read('guest', id, bundle, now),
        createHttpClient: (_) {
          httpCalls++;
          throw StateError('Network forbidden');
        },
      );
      expect(httpCalls, 0);
      expect(result!.items, hasLength(5));
      expect(result.regional, isFalse);
      expect(
        result.items.every((r) => species.contains(r.scientificName)),
        isTrue,
      );
      expect(await db.select(db.syncState).get(), before);
    },
  );
  test(
    'regional candidates remain explicitly regional and never become presence',
    () async {
      final id = await start(point: GridPoint.rounded(64.2, 26));
      await cache(
        local: ['Cottus gobio'],
        regional: ['Cottus gobio', ...species],
      );
      final result = await suggestions.read('guest', id, bundle, now);
      expect(result!.items, hasLength(5));
      expect(
        result.items.map((item) => item.scientificName),
        isNot(contains('Cottus gobio')),
      );
      expect(result.regional, isTrue);
      expect(result.geographyScope, 'river_context');
    },
  );
  test(
    'missing original body or location does not choose another nearby body',
    () async {
      final id = await start(id: null);
      await cache();
      expect(
        (await suggestions.read('guest', id, bundle, now))!.unavailableReason,
        'waterbody_unknown',
      );
      await sessions.complete('guest', id);
      final next = await start();
      expect(
        (await suggestions.read('guest', next, bundle, now))!.unavailableReason,
        'location_unknown',
      );
    },
  );
  test(
    'watch reacts to same body cached species and expiry hides private context',
    () async {
      final id = await start(point: GridPoint.rounded(64.2, 26));
      await cache(local: [species.first]);
      final output = <FishingSpeciesSuggestions?>[];
      final sub = suggestions
          .watch('guest', id, bundle, now)
          .listen(output.add);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(output.last!.items.single.scientificName, species.first);
      final count = output.length;
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'pull_cursor', value: '42'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(output, hasLength(count));
      await cache(local: [species.last]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(output.last!.items.single.scientificName, species.last);
      await (db.delete(
        db.syncState,
      )..where((r) => r.key.equals('guest_mode'))).go();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(output.last, isNull);
      await sub.cancel();
    },
  );
  test('old subscription rejects same-owner ABA', () async {
    final id = await start(point: GridPoint.rounded(64.2, 26));
    await cache();
    final values = <FishingSpeciesSuggestions?>[];
    final sub = suggestions.watch('guest', id, bundle, now).listen(values.add);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'session_generation',
            value: 'new-local-generation',
          ),
        );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(values.last, isNull);
    await sub.cancel();
    expect(await suggestions.read('foreign', id, bundle, now), isNull);
  });
  test('finite sorting excludes unknowns and orders tied names stably', () {
    final fake = _RecordingBundle({
      'Z': 40,
      'A': 40,
      'NaN': double.nan,
      'Infinity': double.infinity,
      'Unknown': null,
    });
    final result = rankFishingSpecies(
      fake,
      [for (final name in fake.indexes.keys) (name: name, family: null)],
      now,
      {},
    );
    expect(result.map((r) => r.scientificName), ['A', 'Z']);
  });
  test(
    'matching local activity weather is reused without nearby substitution',
    () async {
      now = DateTime.utc(2026, 11, 30, 13, 30);
      final id = await start(point: GridPoint.rounded(61, 24));
      await cache(local: [species.first]);
      final fake = _RecordingBundle({species.first: 50});
      Future<void> weather(double lat, double lon) async {
        final data = forecastData();
        data['location'] = {'latitude': lat, 'longitude': lon};
        await db
            .into(db.weatherSnapshots)
            .insert(
              WeatherSnapshotsCompanion.insert(
                kind: 'activity-weather/$lat/$lon',
                latitude: lat,
                longitude: lon,
                payload: jsonEncode(data),
                fetchedAt: now,
              ),
            );
      }

      await weather(62, 25);
      await suggestions.read('guest', id, fake, now);
      expect(fake.facts[species.first]!.containsKey('wind_speed'), isFalse);
      await weather(61, 24);
      await suggestions.read('guest', id, fake, now);
      expect(fake.facts[species.first]!['wind_speed'], 3.4);
      expect(fake.facts[species.first]!['sea_level_pressure'], 102310);
      expect(fake.facts[species.first]!['calendar_month'], 11);
    },
  );
  test('rejects a conflicting inner species body binding', () async {
    final id = await start(point: GridPoint.rounded(64.2, 26));
    await db
        .into(db.waterbodyFishSnapshots)
        .insert(
          WaterbodyFishSnapshotsCompanion.insert(
            waterbodyId: body,
            fetchedAt: now,
            payload: jsonEncode({
              'waterbody_id': 'other',
              'species': [
                {'scientific_name': species.first},
              ],
            }),
          ),
        );
    expect(
      (await suggestions.read('guest', id, bundle, now))!.unavailableReason,
      'invalid_species_cache',
    );
  });
  test(
    'existing cached experience events and context reach the assessment',
    () async {
      now = DateTime.utc(2026, 11, 30, 13, 30);
      final id = await start(point: GridPoint.rounded(61, 24));
      await cache(local: [species.first]);
      final data = forecastData();
      await db
          .into(db.weatherSnapshots)
          .insert(
            WeatherSnapshotsCompanion.insert(
              kind: 'activity-weather/61.0/24.0',
              latitude: 61,
              longitude: 24,
              payload: jsonEncode(data),
              fetchedAt: now,
            ),
          );
      final rows = [
        for (var hour = 10; hour <= 13; hour++)
          {
            'end': DateTime.utc(2026, 11, 30, hour).toIso8601String(),
            'duration_seconds': 3600,
            'source_ids': ['Synthetic source'],
            'precipitation_m': 0.0005,
          },
      ];
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: ExperienceHistoryRepository.key(body, 61, 24),
              value: jsonEncode(rows),
            ),
          );
      final fake = _RecordingBundle({species.first: 50}, experience: true);
      await suggestions.read('guest', id, fake, now);
      expect(fake.facts[species.first]!['rain_duration_hours'], 4);
      expect(
        fake.facts[species.first]!['_experience_history_kind'],
        'saved_forecast_intervals',
      );
      expect(
        fake.facts[species.first]!.containsKey('verified_solar_phase'),
        isTrue,
      );
    },
  );
}

class _RecordingBundle extends HybridBundle {
  new(this.indexes, {bool experience = false})
    : super(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
        experience: experience
            ? FishingExperienceEngine(
                File('assets/models/fishing_experience.json')
                    .readAsStringSync(),
              )
            : null,
      );
  final Map<String, double?> indexes;
  final facts = <String, Map<String, Object?>>{};
  @override
  HybridActivityModel? modelFor(String name, {String? family}) =>
      _RecordingModel(name, indexes[name], facts);
}

class _RecordingModel extends HybridActivityModel {
  new(String name, this.index, this.received)
    : super({'scientific_name': name});
  final double? index;
  final Map<String, Map<String, Object?>> received;
  @override
  HybridAssessment assess(DateTime date, Map<String, Object?> facts) {
    received[this.species] = Map.of(facts);
    return HybridAssessment(
      index: index,
      scores: {},
      branchIndices: {},
      known: [],
      missing: [],
      outside: [],
    );
  }
}
