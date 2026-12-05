import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';

void main() {
  test(
    'legacy source names resolve to one listed species with its evidence',
    () {
      final fish = readFreshwaterAnglingFish([
        {
          'scientific_name': 'Aspius aspius',
          'evidence': [
            {'url': 'https://example.com/legacy'},
          ],
        },
        {
          'scientific_name': 'Leuciscus aspius',
          'family': 'Leuciscidae',
          'evidence': [
            {'url': 'https://example.com/current'},
          ],
        },
        {'scientific_name': 'Cottus gobio'},
      ]).single;
      expect(fish.scientificName, 'Leuciscus aspius');
      expect(fish.family, 'Leuciscidae');
      expect(fish.evidence, hasLength(2));
    },
  );

  test(
    'lake-specific evidence survives offline access without default fish',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final adapter = FakeAdapter();
      for (final (id, species) in [
        ('one', 'Rutilus rutilus'),
        ('two', 'Lota lota'),
        ('unknown', null),
      ]) {
        adapter.on(
          'GET',
          '/waterbodies/$id/fish',
          (_) => json(200, {
            'data': {
              'waterbody_id': id,
              'basin': {'name': 'Fixture basin'},
              'basin_policy': basinEligibilityPolicy,
              'basin_species': [
                {'scientific_name': 'Cottus gobio'},
                if (id == 'unknown')
                  {
                    'scientific_name': 'Rutilus rutilus',
                    'family': 'Leuciscidae',
                    'evidence': <Object?>[],
                  },
              ],
              'status': species == null ? 'unknown' : 'observed',
              'species': [
                if (species != null) ...[
                  {'scientific_name': 'Cottus gobio'},
                  {'scientific_name': species, 'evidence': <Object?>[]},
                ],
              ],
            },
          }),
        );
      }
      final api = ApiClient(
        Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      );
      final repo = WaterbodyFishRepository(db, api);
      for (final id in ['one', 'two', 'unknown']) {
        await repo.refresh(id);
      }
      final reopened = WaterbodyFishRepository(db, api);
      expect(
        (await reopened.watch('one').first)!.species.single.scientificName,
        'Rutilus rutilus',
      );
      expect(
        (await reopened.watch('two').first)!.species.single.scientificName,
        'Lota lota',
      );
      expect((await reopened.watch('unknown').first)!.species, isEmpty);
      final basinFish =
          (await reopened.watch('unknown').first)!.basinSpecies.single;
      expect(basinFish.scientificName, 'Rutilus rutilus');
      expect(basinFish.family, 'Leuciscidae');
      expect(await reopened.watch('unseen').first, isNull);
      await reopened.refresh('one');
      expect(adapter.requests.length, 3);
    },
  );
  test(
    'unfiltered old basin cache is hidden and refreshed immediately',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final adapter = FakeAdapter();
      Map<String, Object?> response({bool current = false}) => {
        'data': {
          'waterbody_id': 'pond',
          'status': 'observed',
          'species': [
            {'scientific_name': 'Rutilus rutilus', 'evidence': <Object?>[]},
          ],
          'basin_policy': current
              ? basinEligibilityPolicy
              : 'inland-habitat/v1',
          'basin_species': [
            {
              'scientific_name': current ? 'Cyprinus carpio' : 'Mugil cephalus',
              'evidence': <Object?>[],
            },
          ],
        },
      };
      adapter.on('GET', '/waterbodies/pond/fish', (_) => json(200, response()));
      final api = ApiClient(
        Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      );
      final repo = WaterbodyFishRepository(db, api);
      await repo.refresh('pond');
      var facts = (await repo.watch('pond').first)!;
      expect(facts.basinSpecies, isEmpty);
      expect(facts.species.single.scientificName, 'Rutilus rutilus');
      adapter.on(
        'GET',
        '/waterbodies/pond/fish',
        (_) => json(200, response(current: true)),
      );
      await repo.refresh('pond');
      facts = (await repo.watch('pond').first)!;
      expect(facts.basinSpecies.single.scientificName, 'Cyprinus carpio');
      expect(adapter.requests, hasLength(2));
      adapter.routes.clear();
      expect((await repo.watch('pond').first)!.basinSpecies, hasLength(1));
    },
  );
}
