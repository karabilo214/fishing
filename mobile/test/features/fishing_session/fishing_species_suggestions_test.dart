import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/data/experience_history_repository.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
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
      await cache(local: [], regional: species);
      final result = await suggestions.read('guest', id, bundle, now);
      expect(result!.items, hasLength(5));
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
