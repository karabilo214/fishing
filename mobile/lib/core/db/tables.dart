import 'package:drift/drift.dart';

/// Status of a queued local change (docs/OFFLINE_SYNC.md).
enum OutboxStatus { pending, processing, synced, retry, conflict, failed }

/// Key-value state of the sync engine (e.g. the pull cursor).
class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Persistent queue of local changes waiting to be pushed.
class Outbox extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Generated once when queued; re-sending the same op is safe on the server.
  TextColumn get opId => text().unique()();
  TextColumn get entity => text()();
  TextColumn get recordId => text()();
  TextColumn get action => text()();
  IntColumn get baseVersion => integer().nullable()();

  /// JSON object with the changed fields.
  TextColumn get data => text()();
  TextColumn get status => textEnum<OutboxStatus>()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// Local copy of the user's profile (server entity "profile").
class Profiles extends Table {
  TextColumn get userId => text()();
  TextColumn get publicId => text()();
  TextColumn get nickname => text().nullable()();
  TextColumn get countryCode => text().nullable()();
  TextColumn get experience => text().nullable()();
  TextColumn get fishingFrom => text().nullable()();

  /// JSON array of method codes.
  TextColumn get fishingMethods => text().withDefault(const Constant('[]'))();

  /// Server version this copy is based on.
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {userId};
}

/// Local copy of display units (server entity "preferences").
class Preferences extends Table {
  TextColumn get userId => text()();
  TextColumn get lengthUnit => text()();
  TextColumn get distanceUnit => text()();
  TextColumn get weightUnit => text()();
  TextColumn get temperatureUnit => text()();
  TextColumn get speedUnit => text()();
  TextColumn get pressureUnit => text()();
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {userId};
}

/// Last fetched weather facts for the user's approximate location (§24:
/// the home screen reads only this copy and shows how old it is).
///
/// One row per kind ("forecast", "astronomy"); coordinates are already
/// rounded to the 0.01° grid sent to the server.
class WeatherSnapshots extends Table {
  TextColumn get kind => text()();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();

  /// The API response `data` object as JSON.
  TextColumn get payload => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {kind};
}

/// Waterbodies the user has opened on the map, so a tap finds them again
/// without a network (§24). Only facts from the API: outline, name and the
/// depths response as returned.
@DataClassName('WaterbodyCardRow')
class WaterbodyCards extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().nullable()();

  /// GeoJSON Polygon or MultiPolygon of the shoreline (simplified).
  TextColumn get outline => text()();

  /// Bounding box of [outline] for the lookup prefilter.
  RealColumn get minLatitude => real()();
  RealColumn get minLongitude => real()();
  RealColumn get maxLatitude => real()();
  RealColumn get maxLongitude => real()();

  /// `GET /waterbodies/{id}/depths` `data` object as JSON.
  TextColumn get depths => text()();

  /// `GET /waterbodies/{id}` `data` object without the outline (v4).
  TextColumn get details => text().nullable()();

  /// `GET /weather/forecast` `data` object for a point inside it (v4).
  TextColumn get weather => text().nullable()();
  DateTimeColumn get weatherFetchedAt => dateTime().nullable()();
  DateTimeColumn get fetchedAt => dateTime()();
  DateTimeColumn get viewedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Favourite waterbodies (roadmap 2.3.6). A guest's stay on the phone; an
/// account's are synchronised as entity "favorite_waterbody". Name and point
/// let the list work before a waterbody is opened again.
@DataClassName('FavoriteWaterbodyRow')
class FavoriteWaterbodies extends Table {
  TextColumn get userId => text()();
  TextColumn get waterbodyId => text()();
  TextColumn get name => text().nullable()();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();
  DateTimeColumn get addedAt => dateTime()();

  /// Server version; 0 until the server confirms it.
  IntColumn get version => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {userId, waterbodyId};
}

/// Pictures shown on the home screen's waterbody cards (photo or satellite
/// view from open sources), kept so the cards look the same without a
/// network. Only pictures of the current suggestions stay.
class CachedImages extends Table {
  /// The path the API gave, relative to its root (includes a version).
  TextColumn get url => text()();
  BlobColumn get bytes => blob()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {url};
}

/// Private prospective forecast and a later reported result; local only.
class ActivityChecks extends Table {
  TextColumn get id => text()();
  TextColumn get ownerId => text()();
  TextColumn get waterbodyId => text()();
  TextColumn get species => text()();
  TextColumn get modelVersion => text()();
  TextColumn get inputs => text()();
  TextColumn get prediction => text()();
  DateTimeColumn get createdAt => dateTime()();
  IntColumn get observedCount => integer().nullable()();
  RealColumn get durationSeconds => real().nullable()();
  DateTimeColumn get reportedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Public species evidence cached separately for each actual waterbody.
class WaterbodyFishSnapshots extends Table {
  TextColumn get waterbodyId => text()();
  TextColumn get payload => text()();
  DateTimeColumn get fetchedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {waterbodyId};
}

/// A private checked AI response; the UI never reads the network directly.
@DataClassName('RecommendationSnapshotRow')
class RecommendationSnapshots extends Table {
  TextColumn get userId => text()();
  TextColumn get scopeKey => text()();
  TextColumn get payload => text().nullable()();
  BoolColumn get isCurrent => boolean().withDefault(const Constant(false))();
  DateTimeColumn get checkedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {userId, scopeKey};
}

enum RecommendationRequestPhase { waiting, queued, running, succeeded, failed }

/// The last explicit request for a scope, retained across network loss/restart.
@DataClassName('RecommendationRequestRow')
class RecommendationRequests extends Table {
  TextColumn get userId => text()();
  TextColumn get scopeKey => text()();
  TextColumn get requestKey => text()();
  TextColumn get operationId => text().nullable()();
  TextColumn get phase => textEnum<RecommendationRequestPhase>()();
  TextColumn get errorCode => text().nullable()();
  IntColumn get quotaUnits => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {userId, scopeKey};
}

/// Private historical routes, isolated by owner
/// and the complete requested context.
@DataClassName('WaterbodyTravelSnapshotRow')
class WaterbodyTravelSnapshots extends Table {
  TextColumn get ownerId => text()();
  TextColumn get contextKey => text()();
  TextColumn get waterbodyId => text()();
  TextColumn get payload => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {ownerId, contextKey};
}

/// Private trip intent, kept offline for guests and isolated by account.
@DataClassName('TripDraftRow')
class TripDrafts extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  IntColumn get version => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {ownerId, id};
}

/// Objective observations for an exact trip request; never the home forecast.
@DataClassName('TripFactSnapshotRow')
class TripFactSnapshots extends Table {
  TextColumn get ownerId => text()();
  TextColumn get tripId => text()();
  TextColumn get contextKey => text()();
  TextColumn get payload => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {ownerId, tripId, contextKey};
}

/// Private manually entered tackle, with server CAS version and local intent.
@DataClassName('TackleItemRow')
class TackleItems extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  IntColumn get version => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, id};
}

/// Durable cross-database photo work, committed with its tackle mutation.
@DataClassName('TackleMediaIntentRow')
class TackleMediaIntents extends Table {
  TextColumn get id => text()();
  TextColumn get ownerId => text()();
  TextColumn get tackleId => text()();
  TextColumn get action => text()();
  TextColumn get photoIds => text()();
  TextColumn get payload => text()();
  TextColumn get state => text()();
  DateTimeColumn get createdAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Private explicit photo-recognition requests and validated replies.
@DataClassName('TackleRecognitionRow')
class TackleRecognitions extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, id};
}

/// Public catalog snapshots; retained across account changes.
@DataClassName('SpeciesCatalogSnapshotRow')
class SpeciesCatalogSnapshots extends Table {
  TextColumn get id => text()();
  TextColumn get version => text()();
  TextColumn get metadata => text()();
  TextColumn get state => text()();
  DateTimeColumn get createdAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Public taxonomy/name facts staged page by page, activated as one snapshot.
@TableIndex(
  name: 'species_taxa_search_order',
  columns: {#snapshotId, #searchText, #id},
)
@DataClassName('SpeciesTaxonRow')
class SpeciesTaxa extends Table {
  TextColumn get snapshotId => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  TextColumn get searchText => text()();
  @override
  Set<Column<Object>> get primaryKey => {snapshotId, id};
}

/// Public active snapshot pointer and explicit-download progress.
@DataClassName('SpeciesCatalogStateRow')
class SpeciesCatalogState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DataClassName('FishRecognitionRow')
class FishRecognitions extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {ownerId, id};
}

@DataClassName('FishRecognitionReviewRow')
class FishRecognitionReviews extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {ownerId, id};
}

/// Public published category labels; independent of private inventory and
/// sessions.
@DataClassName('TackleCategoryCatalogRow')
class TackleCategoryCatalogs extends Table {
  TextColumn get key => text()();
  TextColumn get payload => text()();
  DateTimeColumn get fetchedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Private fishing records retained for the same owner after logout.
@TableIndex.sql(
  'CREATE UNIQUE INDEX fishing_sessions_one_active_owner '
  "ON fishing_sessions (owner_id) WHERE status = 'active'",
)
@DataClassName('FishingSessionRow')
class FishingSessions extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get status => text()();
  TextColumn get payload => text()();
  IntColumn get version => integer()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, id};
}

/// Private marks; local order belongs to the originating device.
@TableIndex.sql(
  'CREATE INDEX fishing_events_session_ordinal '
  'ON fishing_events (owner_id, session_id, local_ordinal)',
)
@DataClassName('FishingEventRow')
class FishingEvents extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get sessionId => text()();
  IntColumn get version => integer()();
  IntColumn get localOrdinal => integer()();
  TextColumn get type => text()();
  BoolColumn get deleted => boolean()();
  DateTimeColumn get occurredAt => dateTime()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, id};
  @override
  List<String> get customConstraints => [
    // Composite SQL must remain one constraint list entry.
    // ignore: lines_longer_than_80_chars
    'FOREIGN KEY (owner_id, session_id) REFERENCES fishing_sessions (owner_id, id)',
  ];
}

/// Private catch details. The existing catch-mark UUID is the identity.
@DataClassName('CatchDetailRow')
class CatchDetails extends Table {
  TextColumn get ownerId => text()();
  TextColumn get eventId => text()();
  TextColumn get sessionId => text()();
  IntColumn get version => integer()();
  BoolColumn get deleted => boolean()();
  TextColumn get payload => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, eventId};
  @override
  List<String> get customConstraints => [
    // Owner and event are one composite reference.
    'FOREIGN KEY (owner_id, event_id) REFERENCES fishing_events (owner_id, id)',
  ];
}

@DataClassName('CatchPhotoLinkRow')
class CatchPhotoLinks extends Table {
  TextColumn get ownerId => text()();
  TextColumn get eventId => text()();
  TextColumn get mediaId => text()();
  TextColumn get scope => text()();
  IntColumn get position => integer().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, eventId, mediaId};
  @override
  List<String> get customConstraints => [
    // Owner and catch are one composite reference.
    // ignore: lines_longer_than_80_chars
    'FOREIGN KEY (owner_id, event_id) REFERENCES catch_details (owner_id, event_id)',
  ];
}

@DataClassName('MediaDeletionGuardRow')
class MediaDeletionGuards extends Table {
  TextColumn get ownerId => text()();
  TextColumn get mediaId => text()();
  TextColumn get token => text()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get reason => text().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, mediaId};
}

/// Owner-local setting, retained on logout; absence means enabled.
@DataClassName('FishingAutoPreferenceRow')
class FishingAutoPreferences extends Table {
  TextColumn get ownerId => text()();
  BoolColumn get enabled => boolean()();
  IntColumn get version => integer()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId};
}

/// Only distance/accuracy/time/source receipts, never sensor coordinates.
@DataClassName('FishingAutoCandidateRow')
class FishingAutoCandidates extends Table {
  TextColumn get ownerId => text()();
  TextColumn get sessionId => text()();
  IntColumn get version => integer()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, sessionId};
  @override
  List<String> get customConstraints => [
    // Composite foreign key is a single SQL constraint.
    // ignore: lines_longer_than_80_chars
    'FOREIGN KEY (owner_id, session_id) REFERENCES fishing_sessions (owner_id, id)',
  ];
}

/// Immutable completion receipt; legacy/manual completions have no receipt.
@DataClassName('FishingCompletionEvidenceRow')
class FishingCompletionEvidence extends Table {
  TextColumn get ownerId => text()();
  TextColumn get sessionId => text()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, sessionId};
  @override
  List<String> get customConstraints => [
    // Composite foreign key is a single SQL constraint.
    // ignore: lines_longer_than_80_chars
    'FOREIGN KEY (owner_id, session_id) REFERENCES fishing_sessions (owner_id, id)',
  ];
}

/// Authoritative private place-photo links, independent of the immutable start.
@DataClassName('FishingPlacePhotoRow')
class FishingPlacePhotos extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get sessionId => text()();
  TextColumn get mediaId => text()();
  IntColumn get version => integer()();
  BoolColumn get deleted => boolean()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, id};
  @override
  List<String> get customConstraints => [
    // Composite foreign key is a single SQL constraint.
    // ignore: lines_longer_than_80_chars
    'FOREIGN KEY (owner_id, session_id) REFERENCES fishing_sessions (owner_id, id)',
  ];
}

/// Private calibration never synchronized with the photo link.
@DataClassName('FishingCameraPoseRow')
class FishingCameraPoses extends Table {
  TextColumn get ownerId => text()();
  TextColumn get photoId => text()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, photoId};
  @override
  List<String> get customConstraints => [
    // The composite foreign key must remain one SQL constraint.
    // ignore: lines_longer_than_80_chars
    'FOREIGN KEY (owner_id, photo_id) REFERENCES fishing_place_photos (owner_id, id) ON DELETE CASCADE',
  ];
}

/// Owner-scoped explicit place-photo analyses and validated cached results.
@DataClassName('PhotoAnalysisRow')
class PhotoAnalyses extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, id};
}

/// Owner-retained intent and baseline; the transient global outbox is rebuilt.
@DataClassName('FishingSyncRecordRow')
class FishingSyncRecords extends Table {
  TextColumn get ownerId => text()();
  TextColumn get entity => text()();
  TextColumn get recordId => text()();
  TextColumn get payload => text()();
  TextColumn get baseline => text().nullable()();
  IntColumn get serverVersion => integer().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(true))();
  TextColumn get opId => text().nullable()();
  TextColumn get sentPayload => text().nullable()();
  TextColumn get conflict => text().nullable()();
  TextColumn get failureHistory => text().withDefault(const Constant('[]'))();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, entity, recordId};
}

/// Durable pull staging: child-before-parent never drops a private record.
@DataClassName('FishingSyncInboxRow')
class FishingSyncInbox extends Table {
  TextColumn get ownerId => text()();
  TextColumn get entity => text()();
  TextColumn get recordId => text()();
  IntColumn get serverVersion => integer()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {ownerId, entity, recordId};
}

@DataClassName('FishingSyncOwnerRow')
class FishingSyncOwners extends Table {
  TextColumn get ownerId => text()();
  TextColumn get deviceId => text()();
  BoolColumn get baselineLoaded =>
      boolean().withDefault(const Constant(false))();
  @override
  Set<Column<Object>> get primaryKey => {ownerId};
}

/// Owner-scoped feedback, including retained offline intent and CAS conflicts.
@DataClassName('RecommendationFeedbackRow')
class RecommendationFeedback extends Table {
  TextColumn get ownerId => text()();
  TextColumn get id => text()();
  TextColumn get response => text().nullable()();
  TextColumn get pendingResponse => text().nullable()();
  IntColumn get version => integer().nullable()();
  BoolColumn get conflict => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {ownerId, id};
}

/// Public relief envelopes, isolated by waterbody, dataset and complete survey.
class ReliefSnapshotCaches extends Table {
  TextColumn get waterbodyId => text()();
  TextColumn get datasetId => text()();
  TextColumn get scopeKey => text().withDefault(const Constant('waterbody'))();
  TextColumn get payload => text()();
  TextColumn get payloadSha256 => text()();
  DateTimeColumn get checkedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {waterbodyId, datasetId, scopeKey};
}
