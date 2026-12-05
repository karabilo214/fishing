import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/units/depth_range.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

final Provider<FishingSession?> homeFishingSessionProvider =
    Provider.autoDispose((ref) {
      final owner = ref.watch(mediaOwnerContextProvider).ownerId;
      return owner == null
          ? null
          : ref.watch(activeFishingSessionProvider(owner)).asData?.value;
    });

final Provider<DepthRange?> activeRigDepthProvider = Provider.autoDispose((
  ref,
) {
  final session = ref.watch(homeFishingSessionProvider);
  if (session == null) return null;
  return ref
      .watch(fishingRigProvider((owner: session.ownerId, id: session.id)))
      .asData
      ?.value
      ?.workingDepth;
});

/// Personally observed combinations of waterbody, species, method and tackle
/// that is still available in the same owner's box.
final StreamProviderFamily<Map<String, Set<String>>, String>
fishingEquipmentEvidenceProvider = StreamProvider.autoDispose
    .family<Map<String, Set<String>>, String>((ref, method) {
      final owner = ref.watch(mediaOwnerContextProvider).ownerId;
      if (owner == null) return Stream.value(const {});
      final items = ref.watch(tackleItemsProvider(owner)).asData?.value;
      final available = {
        if (items != null)
          for (final item in items)
            if (item.eligible) item.id,
      };
      if (available.isEmpty) return Stream.value(const {});

      final db = ref.watch(appDatabaseProvider);
      return db
          .customSelect(
            r'''
        SELECT DISTINCT
               json_extract(s.payload, '$.input.waterbody_id') AS waterbody,
               json_extract(c.payload, '$.input.species.scientific_name')
                 AS species,
               gear.value AS tackle
        FROM catch_details c
        JOIN fishing_sessions s ON s.owner_id = c.owner_id AND s.id = c.session_id
        JOIN fishing_events e ON e.owner_id = c.owner_id AND e.id = c.event_id
          AND e.session_id = c.session_id
        JOIN json_each(c.payload, '$.input.tackle_ids') gear
        WHERE c.owner_id = ? AND c.deleted = 0 AND e.deleted = 0
          AND s.status IN ('active', 'completed')
          AND json_extract(s.payload, '$.input.method') = ?
          AND json_extract(s.payload, '$.input.waterbody_id') IS NOT NULL
          AND json_extract(c.payload, '$.input.species.scientific_name') IS NOT NULL
        ''',
            variables: [Variable(owner), Variable(method)],
            readsFrom: {db.catchDetails, db.fishingEvents, db.fishingSessions},
          )
          .watch()
          .map((rows) {
            final evidence = <String, Set<String>>{};
            for (final row in rows) {
              if (!available.contains(row.read<String>('tackle'))) continue;
              final species = freshwaterAnglingName(
                row.read<String>('species'),
              );
              if (species != null) {
                (evidence[row.read<String>('waterbody')] ??= {}).add(species);
              }
            }
            return evidence;
          });
    });
