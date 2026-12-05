import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:fishtactix/core/db/app_database.steps.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'app_database.g.dart';

/// Local database: the only source the UI reads from (Offline First, §24).
///
/// Every schema change bumps [schemaVersion] and adds a migration step;
/// `dart run drift_dev make-migrations` stores the schema and generates the
/// migration tests (AC-015: updates keep the history).
@DriftDatabase(
  tables: [
    ReliefSnapshotCaches,
    RecommendationFeedback,
    SyncState,
    Outbox,
    Profiles,
    Preferences,
    WeatherSnapshots,
    WaterbodyCards,
    FavoriteWaterbodies,
    CachedImages,
    ActivityChecks,
    WaterbodyFishSnapshots,
    RecommendationSnapshots,
    RecommendationRequests,
    WaterbodyTravelSnapshots,
    TripDrafts,
    TripFactSnapshots,
    TackleItems,
    TackleMediaIntents,
    TackleRecognitions,
    FishRecognitions,
    FishRecognitionReviews,
    SpeciesCatalogSnapshots,
    SpeciesTaxa,
    SpeciesCatalogState,
    TackleCategoryCatalogs,
    FishingSessions,
    FishingEvents,
    CatchDetails,
    CatchPhotoLinks,
    MediaDeletionGuards,
    FishingAutoPreferences,
    FishingAutoCandidates,
    FishingCompletionEvidence,
    FishingPlacePhotos,
    FishingCameraPoses,
    PhotoAnalyses,
    FishingSyncRecords,
    FishingSyncInbox,
    FishingSyncOwners,
  ],
)
class AppDatabase extends _$AppDatabase {
  new([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'fishtactix',
              // The background sync task may run while the app is open.
              native: const DriftNativeOptions(shareAcrossIsolates: true),
            ),
      );

  @override
  int get schemaVersion => 27;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: stepByStep(
      from1To2: (m, schema) => m.createTable(schema.weatherSnapshots),
      from2To3: (m, schema) => m.createTable(schema.waterbodyCards),
      from3To4: (m, schema) async {
        final t = schema.waterbodyCards;
        await m.addColumn(t, t.details);
        await m.addColumn(t, t.weather);
        await m.addColumn(t, t.weatherFetchedAt);
      },
      from4To5: (m, schema) => m.createTable(schema.favoriteWaterbodies),
      from5To6: (m, schema) => m.createTable(schema.cachedImages),
      from6To7: (m, schema) => m.createTable(schema.activityChecks),
      from8To9: (m, schema) => m.createTable(schema.waterbodyFishSnapshots),
      from26To27: (m, schema) => m.createTable(schema.fishingCameraPoses),
      from25To26: (m, schema) => m.alterTable(
        TableMigration(
          schema.reliefSnapshotCaches,
          newColumns: [schema.reliefSnapshotCaches.scopeKey],
        ),
      ),
      from24To25: (m, schema) => m.createTable(schema.reliefSnapshotCaches),
      from23To24: (m, schema) => m.createTable(schema.recommendationFeedback),
      from22To23: (m, schema) async {
        await m.createTable(schema.fishingSyncRecords);
        await m.createTable(schema.fishingSyncInbox);
        await m.createTable(schema.fishingSyncOwners);
        await customStatement('DROP INDEX fishing_events_session_ordinal');
        await m.createIndex(schema.fishingEventsSessionOrdinal);
      },
      from21To22: (m, schema) => m.createTable(schema.photoAnalyses),
      from20To21: (m, schema) async {
        await m.createTable(schema.fishingAutoPreferences);
        await m.createTable(schema.fishingAutoCandidates);
        await m.createTable(schema.fishingCompletionEvidence);
        await m.createTable(schema.fishingPlacePhotos);
      },
      from19To20: (m, schema) async {
        await m.createTable(schema.catchDetails);
        await m.createTable(schema.catchPhotoLinks);
        await m.createTable(schema.mediaDeletionGuards);
      },
      from18To19: (m, schema) async {
        await m.createTable(schema.fishingEvents);
        await m.createIndex(schema.fishingEventsSessionOrdinal);
      },
      from17To18: (m, schema) async {
        await m.createTable(schema.fishingSessions);
        await m.createIndex(schema.fishingSessionsOneActiveOwner);
      },
      from16To17: (m, schema) => m.createTable(schema.tackleCategoryCatalogs),
      from15To16: (m, schema) async {
        await m.createTable(schema.fishRecognitions);
        await m.createTable(schema.fishRecognitionReviews);
      },
      from14To15: (m, schema) async {
        await m.createTable(schema.speciesCatalogSnapshots);
        await m.createTable(schema.speciesTaxa);
        await m.createTable(schema.speciesCatalogState);
        await m.createIndex(schema.speciesTaxaSearchOrder);
      },
      from13To14: (m, schema) => m.createTable(schema.tackleRecognitions),
      from12To13: (m, schema) async {
        await m.createTable(schema.tackleItems);
        await m.createTable(schema.tackleMediaIntents);
      },
      from11To12: (m, schema) async {
        await m.createTable(schema.tripDrafts);
        await m.createTable(schema.tripFactSnapshots);
      },
      from10To11: (m, schema) => m.createTable(schema.waterbodyTravelSnapshots),
      from9To10: (m, schema) async {
        await m.createTable(schema.recommendationSnapshots);
        await m.createTable(schema.recommendationRequests);
      },
      from7To8: (m, schema) => m.alterTable(
        TableMigration(
          schema.activityChecks,
          columnTransformer: {
            schema.activityChecks.durationSeconds:
                const CustomExpression<double>('duration_minutes * 60.0'),
          },
        ),
      ),
    ),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Clears transient private data. Public catalogues and owner-isolated local
  /// fishing records survive logout/expiry; guest discard is explicit.
  Future<void> clearAll() => transaction(() async {
    for (final table in allTables) {
      if (table.actualTableName == 'sync_state') {
        // Consent intent survives logout until this owner can send it.
        await (delete(
          syncState,
        )..where((r) => r.key.like('pressure-consent-intent/v1/%').not())).go();
        continue;
      }
      if ({
        'species_catalog_snapshots',
        'species_taxa',
        'species_catalog_state',
        'tackle_category_catalogs',
        'recommendation_feedback',
        'fishing_sync_records',
        'fishing_sync_inbox',
        'fishing_sync_owners',
        'fishing_sessions',
        'fishing_events',
        'catch_details',
        'catch_photo_links',
        'media_deletion_guards',
        'fishing_auto_preferences',
        'fishing_auto_candidates',
        'fishing_completion_evidence',
        'fishing_place_photos',
        'fishing_camera_poses',
      }.contains(table.actualTableName)) {
        continue;
      }
      await delete(table).go();
    }
  });
}

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
