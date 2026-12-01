import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/activity_guest_data.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared species model matches Python on real source conditions', () {
    final bundle = HybridBundle(
      File('assets/models/hybrid_activity.json').readAsStringSync(),
    );
    final fixture = jsonDecode(
      File('../tools/bite_research/fixtures/shared_mobile_parity.json')
          .readAsStringSync(),
    ) as Map<String, Object?>;
    for (final raw in fixture['cases']! as List<Object?>) {
      final row = raw! as Map<String, Object?>;
      final model = bundle.modelFor(row['scientific_name']! as String)!;
      final actual = model.assess(
        DateTime.parse(row['date']! as String),
        row['features']! as Map<String, Object?>,
      );
      for (final key in ['biology', 'neural', 'fusion']) {
        final expected = (row['scores']! as Map<String, Object?>)[key];
        expect(
          actual.scores[key],
          expected == null
              ? isNull
              : closeTo((expected as num).toDouble(), 1e-10),
          reason: '${row['scientific_name']} $key',
        );
      }
      expect(
        actual.index,
        row['index'] == null
            ? isNull
            : closeTo((row['index']! as num).toDouble(), 1e-8),
      );
      expect(model.assess(DateTime(2026, 6, 1, 12), {}).index, isNull);
    }
    for (final name in [
      'Abramis brama',
      'Coregonus albula',
      'Esox lucius',
      'Gymnocephalus cernua',
      'Lota lota',
      'Perca fluviatilis',
      'Rutilus rutilus',
      'Sander lucioperca',
      'Salmo trutta',
    ]) {
      expect(
        bundle
            .modelFor(name)!
            .assess(
              DateTime(2026, 6, 1, 12),
              currentActivityFacts(
                DateTime(2026, 6, 1, 12),
                latitude: 64.2,
                meanDepthM: 8,
              ),
            )
            .index,
        inInclusiveRange(10, 85),
      );
    }
    final unknown = bundle.modelFor('Unknownus unknown', family: 'Cyprinidae')!;
    expect(
      (unknown.json['fixed_features']! as Map<String, Object?>)['taxon_family'],
      'Cyprinidae',
    );
    final transferred = bundle.modelFor('Scardinius erythrophthalmus')!;
    expect(transferred.json['direct_species_support'], 0);
    expect(
      transferred
          .assess(
            DateTime(2026, 6, 1, 12),
            currentActivityFacts(DateTime(2026, 6, 1, 12), latitude: 61),
          )
          .index,
      isNotNull,
    );
  });

  final fixture = jsonDecode(
    File('../tools/bite_research/fixtures/hybrid_mobile_parity.json')
        .readAsStringSync(),
  ) as Map<String, Object?>;
  final models = (fixture['models']! as List<Object?>)
      .map((m) => HybridActivityModel(m! as Map<String, Object?>))
      .toList();
  test(
    'device repeats every real held-out forecast, native and phone inputs',
    () {
      final cases = fixture['cases']! as List<Object?>;
      expect(cases.length, 220);
      for (final raw in cases) {
        final row = raw! as Map<String, Object?>;
        final actual = models[row['model']! as int].assess(
          DateTime.parse(row['date']! as String),
          row['features']! as Map<String, Object?>,
        );
        final expected = row['scores']! as Map<String, Object?>;
        for (final key in ['biology', 'neural', 'fusion']) {
          expect(
            actual.scores[key],
            expected[key] == null
                ? isNull
                : closeTo((expected[key]! as num).toDouble(), 1e-10),
          );
        }
        expect(
          actual.index,
          row['index'] == null
              ? isNull
              : closeTo((row['index']! as num).toDouble(), 1e-8),
        );
      }
    },
  );
  test('calendar reconstruction matches the real source dates', () {
    for (final raw in fixture['cases']! as List<Object?>) {
      final row = raw! as Map<String, Object?>;
      final date = DateTime.parse(row['date']! as String);
      final facts = currentActivityFacts(date);
      final source = row['features']! as Map<String, Object?>;
      for (final key in [
        'season_sin',
        'season_cos',
        'moon_illuminated_fraction',
      ]) {
        expect(facts[key], closeTo((source[key]! as num).toDouble(), 1e-12));
      }
    }
  });
  test('empty input yields no index, typical input is fifty', () {
    for (final model in models) {
      expect(model.assess(DateTime(2024, 8), {}).index, isNull);
      final typical =
          (model.json['references']! as Map<String, Object?>)['8']!
              as Map<String, Object?>;
      expect(model.assess(DateTime(2024, 8), typical).index, closeTo(50, 1e-8));
    }
  });
  test(
    'calendar uses exact training definitions and identifies extrapolation',
    () {
      final facts = currentActivityFacts(DateTime(2026, 12), latitude: 61);
      expect(facts['water_temperature'], isNull);
      final result = models.last.assess(DateTime(2026, 12), facts);
      expect(result.index, inInclusiveRange(10, 85));
      expect(result.outside, contains('month'));
      expect(result.missing, contains('water_temperature'));
      expect(currentActivityFacts(DateTime(2024))['season_sin'], 0);
    },
  );
  group('private prospective feedback', () {
    late AppDatabase db;
    late ActivityChecksRepository repo;
    final at = DateTime.utc(2026, 12, 1, 10);
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repo = ActivityChecksRepository(db);
    });
    tearDown(() => db.close());
    Future<void> save() => repo.save(
      owner: 'guest',
      waterbody: 'lake',
      species: 'Esox lucius',
      version: 'test-version',
      at: at,
      inputs: currentActivityFacts(at),
      prediction: models.last.assess(at, currentActivityFacts(at)),
    );
    test(
      'zero outcome is saved without changing the original prediction',
      () async {
        await save();
        final before = (await repo.watch('guest', 'lake').first).single;
        await repo.result(
          owner: 'guest',
          id: before.id,
          count: 0,
          minutes: 60,
          at: at.add(const Duration(hours: 1)),
        );
        final after = (await repo.watch('guest', 'lake').first).single;
        expect(after.prediction, before.prediction);
        expect(after.inputs, before.inputs);
        expect(after.modelVersion, 'test-version');
        expect(after.observedCount, 0);
        expect(after.durationSeconds, 3600);
        expect(await repo.watch('other', 'lake').first, isEmpty);
        await expectLater(
          repo.result(
            owner: 'other',
            id: before.id,
            count: 1,
            minutes: 60,
            at: at.add(const Duration(hours: 1)),
          ),
          throwsArgumentError,
        );
        await expectLater(
          repo.result(
            owner: 'guest',
            id: before.id,
            count: 1,
            minutes: 60,
            at: at.add(const Duration(hours: 1)),
          ),
          throwsStateError,
        );
      },
    );
    test('feedback stores duration in base seconds', () async {
      await save();
      final saved = (await repo.watch('guest', 'lake').first).single;
      await repo.result(
        owner: 'guest',
        id: saved.id,
        count: 0,
        minutes: 60,
        at: at.add(const Duration(hours: 1)),
      );
      final stored = await db
          .customSelect('SELECT duration_seconds FROM activity_checks')
          .getSingle();
      expect(stored.read<double>('duration_seconds'), 3600);
    });
    test(
      'rejects invalid outcomes and retrospective result timestamps',
      () async {
        await save();
        final before = (await repo.watch('guest', 'lake').first).single;
        for (final (count, duration) in [
          (-1, 60.0),
          (0, 0.0),
          (1, double.nan),
        ]) {
          await expectLater(
            repo.result(
              owner: 'guest',
              id: before.id,
              count: count,
              minutes: duration,
              at: at,
            ),
            throwsArgumentError,
          );
        }
        await expectLater(
          repo.result(
            owner: 'guest',
            id: before.id,
            count: 0,
            minutes: 10,
            at: at.subtract(const Duration(minutes: 1)),
          ),
          throwsArgumentError,
        );
      },
    );
    test(
      'guest data transfers only through the consent handler, stays local',
      () async {
        await save();
        final guest = ActivityGuestData(db);
        expect(await guest.hasData(), isTrue);
        await guest.transferTo('account');
        expect(await guest.hasData(), isFalse);
        expect(await repo.watch('account', 'lake').first, hasLength(1));
        expect(await db.select(db.outbox).get(), isEmpty);
        await save();
        await guest.discard();
        expect(await repo.watch('guest', 'lake').first, isEmpty);
        expect(await repo.watch('account', 'lake').first, hasLength(1));
      },
    );
  });
}
