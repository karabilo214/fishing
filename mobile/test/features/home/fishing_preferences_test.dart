import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_activity_provider.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/fishing_session/data/active_fishing_preferences.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'active target controls assessment and can fall back to basin evidence',
    () async {
      final now = DateTime.utc(2026, 6, 1, 12);
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      final session = FishingSession(
        id: 'session',
        ownerId: 'guest',
        version: 1,
        startedAt: now,
        input: FishingStartInput(
          placeName: 'Lake',
          targetSpecies: SpeciesSelection(
            speciesId: '00000000-0000-0000-0000-000000000001',
            scientificName: 'Esox lucius',
            catalogVersion: 'a' * 64,
          ),
        ),
        initialSnapshot: FishingInitialSnapshot(
          capturedAt: now,
          sections: {
            for (final key in FishingInitialSnapshot.keys)
              key: FishingConditionSnapshot(
                status: 'no_data',
                reason: 'fixture',
              ),
          },
        ),
      );
      final container = ProviderContainer(
        overrides: [
          homeFishingSessionProvider.overrideWithValue(session),
          activeRigDepthProvider.overrideWithValue(null),
          hybridBundleProvider.overrideWith((ref) async => bundle),
          activityClockProvider.overrideWith((ref) => Stream.value(now)),
          activityWeatherProvider.overrideWith((ref, id) => Stream.value(null)),
          surfaceTemperatureProvider.overrideWith(
            (ref, id) => Stream.value(null),
          ),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(
                species: const [LocalFish('Perca fluviatilis')],
                basinSpecies: id == 'basin'
                    ? const [LocalFish('Esox lucius')]
                    : const [],
                status: 'known',
                at: now,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      for (final id in ['basin', 'missing']) {
        final provider = waterbodyActivityProvider((
          id: id,
          latitude: 64.2,
          longitude: 27.72,
          meanDepthM: 5,
        ));
        final subscription = container.listen(provider, (_, _) {});
        await container.read(hybridBundleProvider.future);
        await container.read(waterbodyFishProvider(id).future);
        await container.read(activityClockProvider.future);
        final activity = await container.read(provider.future);
        if (id == 'basin') {
          expect(activity?.species, 'Esox lucius');
          expect(activity?.regional, isTrue);
        } else {
          expect(activity, isNull);
        }
        subscription.close();
      }
    },
  );

  test(
    'gear evidence requires an available item and the recorded method',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      const tackleId = '00000000-0000-0000-0000-000000000002';
      final now = DateTime.utc(2026, 6, 1, 12);
      await db
          .into(db.fishingSessions)
          .insert(
            FishingSessionsCompanion.insert(
              ownerId: 'guest',
              id: 'session',
              status: 'completed',
              payload: '{"input":{"waterbody_id":"lake","method":"spinning"}}',
              version: 1,
              startedAt: now,
            ),
          );
      await db
          .into(db.fishingEvents)
          .insert(
            FishingEventsCompanion.insert(
              ownerId: 'guest',
              id: 'catch',
              sessionId: 'session',
              version: 1,
              localOrdinal: 1,
              type: 'catch',
              deleted: false,
              occurredAt: now,
              payload: '{}',
            ),
          );
      await db
          .into(db.catchDetails)
          .insert(
            CatchDetailsCompanion.insert(
              ownerId: 'guest',
              eventId: 'catch',
              sessionId: 'session',
              version: 1,
              deleted: false,
              payload:
                  '{"input":{"species":{"scientific_name":"Esox lucius"}, '
                  '"tackle_ids":["$tackleId"]}}',
              createdAt: now,
              updatedAt: now,
            ),
          );

      for (final available in [true, false]) {
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            mediaOwnerContextProvider.overrideWithValue(
              const MediaOwnerContext(
                ownerId: 'guest',
                cloudAllowed: false,
                sessionEpoch: 0,
              ),
            ),
            tackleItemsProvider.overrideWith(
              (ref, owner) => Stream.value([
                TackleItem(
                  id: tackleId,
                  ownerId: owner,
                  data: {
                    'name': 'Lure',
                    'category': 'lures',
                    'available': available,
                    'created_at': now.toIso8601String(),
                    'updated_at': now.toIso8601String(),
                  },
                ),
              ]),
            ),
          ],
        );
        try {
          final tackle = container.listen(
            tackleItemsProvider('guest'),
            (_, _) {},
          );
          await container.read(tackleItemsProvider('guest').future);
          final spinning = fishingEquipmentEvidenceProvider('spinning');
          final feeder = fishingEquipmentEvidenceProvider('feeder');
          final spinningSubscription = container.listen(spinning, (_, _) {});
          final feederSubscription = container.listen(feeder, (_, _) {});
          final result = await container.read(spinning.future);
          if (available) {
            expect(result, {
              'lake': {'Esox lucius'},
            });
          } else {
            expect(result, isEmpty);
          }
          expect(await container.read(feeder.future), isEmpty);
          spinningSubscription.close();
          feederSubscription.close();
          tackle.close();
        } finally {
          container.dispose();
        }
      }
    },
  );
}
