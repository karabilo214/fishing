import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_camera_capture.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_camera_pose.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/local_media_references.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

typedef PlacePhotoValidator = Future<CatchPhotoBinding?> Function(
  String owner,
  String mediaId,
);
final fishingPlacePhotoRepositoryProvider =
    Provider<FishingPlacePhotoRepository>((ref) {
      final repo = FishingPlacePhotoRepository(
        ref.watch(appDatabaseProvider),
        sessions: ref.watch(fishingSessionRepositoryProvider),
        media: () => ref.read(mediaRepositoryProvider),
        isOwner: (owner) =>
            ref.read(mediaOwnerContextProvider).ownerId == owner,
        epoch: () => ref.read(mediaOwnerContextProvider).sessionEpoch,
        validatePhoto: (owner, id) async {
          final assets = await ref
              .read(localMediaReferencesProvider)
              .validateNewAttachments(owner, [id]);
          final asset = assets.single;
          String? canonical;
          final variants = asset.remote?['variants'];
          if (variants is List<Object?>) {
            for (final entry in variants) {
              if (entry is Map<String, Object?> &&
                  entry['variant'] == 'processed' &&
                  entry['sha256'] is String) {
                canonical = entry['sha256']! as String;
              }
            }
          }
          return CatchPhotoBinding(
            mediaId: asset.id,
            localProcessedSha256: asset.processed!.sha256,
            canonicalSourceSha256: canonical,
          );
        },
      );
      ref.onDispose(repo.dispose);
      return repo;
    });
// Explicit owner/session and result types define the public stream family.
// ignore: specify_nonobvious_property_types
final fishingPlacePhotosProvider = StreamProvider.autoDispose
    .family<List<FishingPlacePhoto>, FishingSessionKey>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingPlacePhotoRepositoryProvider)
          .watchPhotos(key.owner, key.id);
    });

typedef FishingPlaceImageKey = ({String owner, String photoId, bool thumbnail});
typedef _PlaceImageGate = ({String? mediaId, String fingerprint});

// Drift invalidates by table. Compare only the records that gate this preview.
// ignore: specify_nonobvious_property_types
final _placeImageGateProvider = StreamProvider.autoDispose
    .family<_PlaceImageGate, ({String owner, String photoId})>((ref, key) {
      final db = ref.watch(appDatabaseProvider);
      return db
          .customSelect(
            '''
            WITH photo AS (
              SELECT * FROM fishing_place_photos WHERE owner_id = ?1 AND id = ?2
            )
            SELECT 'photo' AS source, media_id AS id,
              json_array(session_id, version, deleted, payload) AS value
              FROM photo
            UNION ALL
            SELECT 'session', key, value FROM sync_state
              WHERE key IN (
                'account', 'guest_mode', 'session_ending', 'session_generation'
              )
            UNION ALL
            SELECT 'guard', media_id, token FROM media_deletion_guards
              WHERE owner_id = ?1 AND media_id = (SELECT media_id FROM photo)
            UNION ALL
            SELECT 'intent', id, photo_ids FROM tackle_media_intents
              WHERE owner_id = ?1 AND action = 'delete'
            ORDER BY source, id
            ''',
            variables: [
              Variable.withString(key.owner),
              Variable.withString(key.photoId),
            ],
            readsFrom: {
              db.fishingPlacePhotos,
              db.mediaDeletionGuards,
              db.tackleMediaIntents,
              db.syncState,
            },
          )
          .watch()
          .map(
            (rows) => (
              mediaId: rows
                  .where((row) => row.read<String>('source') == 'photo')
                  .firstOrNull
                  ?.read<String>('id'),
              fingerprint: jsonEncode([for (final row in rows) row.data]),
            ),
          )
          .distinct();
    });

// The family arguments specify the selected asset and job records.
// ignore: specify_nonobvious_property_types
final _placeImageMediaProvider = StreamProvider.autoDispose
    .family<({String? asset, String? job}), ({String owner, String mediaId})>((
      ref,
      key,
    ) {
      final vault = ref.watch(mediaVaultProvider);
      return vault
          .customSelect(
            '''
            SELECT
              (SELECT payload FROM vault_assets WHERE owner_id = ?1 AND id = ?2)
                AS asset,
              (SELECT payload FROM vault_jobs
                WHERE owner_id = ?1 AND asset_id = ?2) AS job
            ''',
            variables: [
              Variable.withString(key.owner),
              Variable.withString(key.mediaId),
            ],
            readsFrom: {vault.vaultAssets, vault.vaultJobs},
          )
          .watchSingle()
          .map(
            (row) => (
              asset: row.readNullable<String>('asset'),
              job: row.readNullable<String>('job'),
            ),
          )
          .distinct();
    });

// Explicit family key/result types define the local-only preview API.
// ignore: specify_nonobvious_property_types
final fishingPlaceImageProvider = FutureProvider.autoDispose
    .family<Uint8List?, FishingPlaceImageKey>((ref, key) async {
      if (ref.watch(mediaOwnerContextProvider).ownerId != key.owner) {
        return null;
      }
      final repository = ref.watch(fishingPlacePhotoRepositoryProvider);
      final gate = await ref.watch(
        _placeImageGateProvider((owner: key.owner, photoId: key.photoId))
            .future,
      );
      final mediaId = gate.mediaId;
      if (!ref.mounted || mediaId == null) return null;
      await ref.watch(
        _placeImageMediaProvider((owner: key.owner, mediaId: mediaId)).future,
      );
      if (!ref.mounted) return null;
      return await repository.readLocalImage(
        key.owner,
        key.photoId,
        thumbnail: key.thumbnail,
      );
    });

class _PlaceRejected implements Exception {
  const new(this.status);
  final FishingPlacePhotoStatus status;
}

class FishingPlacePhotoRepository {
  new(
    this.db, {
    required this.sessions,
    required this.media,
    required this.isOwner,
    required this.epoch,
    required this.validatePhoto,
    DateTime Function()? clock,
  }) : clock = clock ?? sessions.clock;
  final AppDatabase db;
  final FishingSessionRepository sessions;
  final MediaRepository Function() media;
  final bool Function(String) isOwner;
  final int Function() epoch;
  final PlacePhotoValidator validatePhoto;
  final DateTime Function() clock;
  bool _closed = false;
  void dispose() => _closed = true;
  Future<String?> _generation() =>
      (db.select(db.syncState)
            ..where((r) => r.key.equals('session_generation')))
          .map((r) => r.value)
          .getSingleOrNull();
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
    if (_closed || captured != epoch() || !isOwner(owner)) return false;
    final data = {for (final row in rows) row.key: row.value};
    if (data.containsKey('session_ending') ||
        data['session_generation'] != generation) {
      return false;
    }
    if (owner == 'guest') {
      return data['account'] == null && data['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(data['account'] ?? 'null');
      return account is Map<String, Object?> && account['id'] == owner;
    } on FormatException {
      return false;
    }
  }

  Future<void> _guard(String owner, int captured, String? generation) async {
    if (!await _allowed(owner, captured, generation)) {
      throw const _PlaceRejected(FishingPlacePhotoStatus.unavailable);
    }
  }

  FishingPlacePhoto? _decode(FishingPlacePhotoRow row) {
    try {
      final value = FishingPlacePhoto.fromJson(
        catchObject(jsonDecode(row.payload)),
      );
      return value.ownerId == row.ownerId &&
              value.id == row.id &&
              value.mediaId == row.mediaId &&
              value.sessionId == row.sessionId &&
              value.version == row.version &&
              value.deleted == row.deleted
          ? value
          : null;
    } on Object {
      return null;
    }
  }

  Stream<List<FishingPlacePhoto>> watchPhotos(
    String owner,
    String sessionId,
  ) async* {
    final captured = epoch();
    if (_closed) {
      yield [];
      return;
    }
    final generation = await _generation();
    yield* db
        .customSelect(
          'SELECT 1 AS fishing_place_photos_changed',
          readsFrom: {db.fishingPlacePhotos, db.fishingSessions, db.syncState},
        )
        .watch()
        .asyncMap(
          (_) => db.transaction(() async {
            if (!await _allowed(owner, captured, generation)) {
              return <FishingPlacePhoto>[];
            }
            final parent = await _session(owner, sessionId);
            if (parent == null) return <FishingPlacePhoto>[];
            final rows =
                await (db.select(db.fishingPlacePhotos)
                      ..where(
                        (r) =>
                            r.ownerId.equals(owner) &
                            r.sessionId.equals(sessionId),
                      )
                      ..orderBy([(r) => OrderingTerm.asc(r.id)]))
                    .get();
            final result = <FishingPlacePhoto>[];
            for (final row in rows) {
              final photo = _decode(row);
              if (photo == null) return <FishingPlacePhoto>[];
              if (!photo.deleted) result.add(photo);
            }
            if (!await _allowed(owner, captured, generation)) {
              return <FishingPlacePhoto>[];
            }
            return List.unmodifiable(result);
          }),
        );
  }

  Future<FishingSession?> _session(String owner, String id) async {
    final row =
        await (db.select(db.fishingSessions)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    if (row == null) return null;
    try {
      final value = FishingSession.fromJson(
        catchObject(jsonDecode(row.payload)),
      );
      return value.ownerId == owner &&
              value.id == id &&
              value.version == row.version &&
              value.status == row.status &&
              value.startedAt == row.startedAt &&
              value.endedAt == row.endedAt
          ? value
          : null;
    } on Object {
      return null;
    }
  }

  Future<CatchPhotoBinding> _photo(String owner, String id) async {
    try {
      final value = await validatePhoto(owner, id);
      if (value == null || value.mediaId != id) {
        throw const _PlaceRejected(
          FishingPlacePhotoStatus.referencesUnavailable,
        );
      }
      return value;
    } on FormatException {
      throw const _PlaceRejected(FishingPlacePhotoStatus.referencesUnavailable);
    }
  }

  Future<void> _write(FishingPlacePhoto photo) async {
    await db
        .into(db.fishingPlacePhotos)
        .insertOnConflictUpdate(
          FishingPlacePhotosCompanion.insert(
            ownerId: photo.ownerId,
            id: photo.id,
            sessionId: photo.sessionId,
            mediaId: photo.mediaId,
            version: photo.version,
            deleted: photo.deleted,
            payload: jsonEncode(photo.toJson()),
          ),
        );
    if (photo.deleted) {
      await (db.delete(db.fishingCameraPoses)..where(
            (row) =>
                row.ownerId.equals(photo.ownerId) &
                row.photoId.equals(photo.id),
          ))
          .go();
    }
    await FishingSyncStore(db).photo(photo.ownerId, photo.id);
  }

  Future<Uint8List?> readLocalImage(
    String owner,
    String photoId, {
    bool thumbnail = false,
  }) async {
    final captured = epoch();
    if (_closed) return null;
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        await _guard(owner, captured, generation);
        final row =
            await (db.select(
                  db.fishingPlacePhotos,
                )..where((r) => r.ownerId.equals(owner) & r.id.equals(photoId)))
                .getSingleOrNull();
        final photo = row == null ? null : _decode(row);
        if (photo == null || photo.deleted) return null;
        final binding = await _photo(owner, photo.mediaId);
        if (binding.localProcessedSha256 != photo.localProcessedSha256 ||
            photo.canonicalSourceSha256 != null &&
                binding.canonicalSourceSha256 != photo.canonicalSourceSha256) {
          return null;
        }
        final repository = media();
        final asset = await repository.read(owner, photo.mediaId);
        final processed = asset?.processed;
        if (processed == null ||
            processed.sha256 != photo.localProcessedSha256) {
          return null;
        }
        final selected =
            thumbnail ||
                processed.width > 2048 ||
                processed.height > 2048 ||
                processed.bytes > 8 * 1024 * 1024
            ? asset?.thumbnail
            : processed;
        if (selected == null ||
            selected.bytes > 8 * 1024 * 1024 ||
            selected.width > 2048 ||
            selected.height > 2048) {
          return null;
        }
        final file = await repository.files.resolve(selected.path);
        if (!file.existsSync() || await file.length() != selected.bytes) {
          return null;
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in file.openRead(0, selected.bytes + 1)) {
          builder.add(chunk);
          if (builder.length > selected.bytes) return null;
        }
        final bytes = builder.takeBytes();
        if (bytes.length != selected.bytes ||
            sha256.convert(bytes).toString() != selected.sha256) {
          return null;
        }
        final current = await _photo(owner, photo.mediaId);
        if (current.localProcessedSha256 != photo.localProcessedSha256 ||
            photo.canonicalSourceSha256 != null &&
                current.canonicalSourceSha256 != photo.canonicalSourceSha256) {
          return null;
        }
        await _guard(owner, captured, generation);
        return bytes;
      });
    } on Object {
      return null;
    }
  }

  Future<FishingPlaceCaptureResult> captureAndStart(
    String owner, {
    Future<CameraMediaReceipt?> Function()? capture,
    Future<FishingCameraCapture?> Function()? nativeCapture,
    FishingStartInput? input,
  }) async {
    final captured = epoch();
    if (_closed) {
      return const FishingPlaceCaptureResult(
        FishingPlacePhotoStatus.unavailable,
      );
    }
    final generation = await _generation();
    if (!await _allowed(owner, captured, generation)) {
      return const FishingPlaceCaptureResult(
        FishingPlacePhotoStatus.unavailable,
      );
    }
    final repository = media();
    CameraMediaReceipt? receipt;
    FishingCameraCapture? native;
    try {
      if (nativeCapture == null) {
        receipt = await (capture ?? repository.captureWaterbodyPhoto)();
      } else {
        native = await nativeCapture();
        if (native != null && await _allowed(owner, captured, generation)) {
          receipt = await repository.captureWaterbodyPhoto(
            cameraImage: native.image,
          );
        }
      }
      if (!await _allowed(owner, captured, generation)) {
        return const FishingPlaceCaptureResult(
          FishingPlacePhotoStatus.unavailable,
        );
      }
      if (receipt == null) {
        return const FishingPlaceCaptureResult(
          FishingPlacePhotoStatus.cancelled,
        );
      }
      final camera = receipt;
      final result = await db.transaction(() async {
        await _guard(owner, captured, generation);
        if (!await repository.cameraReceiptCurrent(owner, camera)) {
          throw const _PlaceRejected(
            FishingPlacePhotoStatus.referencesUnavailable,
          );
        }
        final binding = await _photo(owner, camera.mediaId);
        if (binding.localProcessedSha256 != camera.localProcessedSha256) {
          throw const _PlaceRejected(
            FishingPlacePhotoStatus.referencesUnavailable,
          );
        }
        final old =
            await (db.select(db.fishingPlacePhotos)..where(
                  (r) => r.ownerId.equals(owner) & r.id.equals(camera.mediaId),
                ))
                .getSingleOrNull();
        if (old != null) {
          throw const _PlaceRejected(FishingPlacePhotoStatus.conflict);
        }
        final initial = FishingStartInput(
          placePhotoId: camera.mediaId,
          placeName: input?.placeName,
          point: input?.point,
          waterbodyId: input?.waterbodyId,
          section: input?.section,
          targetSpecies: input?.targetSpecies,
          method: input?.method,
          timezone: input?.timezone,
          language: input?.language,
        );
        FishingPlacePhoto? linked;
        final started = await sessions.startOrResumeWithPlacePhoto(
          owner,
          initial,
          receipt: camera,
          media: repository,
          writePhoto: (session) async {
            if (clock().toUtc().isBefore(session.startedAt)) {
              throw const _PlaceRejected(FishingPlacePhotoStatus.unavailable);
            }
            final photo = FishingPlacePhoto(
              ownerId: owner,
              id: camera.mediaId,
              sessionId: session.id,
              mediaId: camera.mediaId,
              version: 1,
              localProcessedSha256: binding.localProcessedSha256,
              canonicalSourceSha256: binding.canonicalSourceSha256,
              linkedAt: clock().toUtc(),
              source: 'camera',
            );
            await _write(photo);
            if (native?.pose case final FishingCameraPose pose) {
              await db
                  .into(db.fishingCameraPoses)
                  .insert(
                    FishingCameraPosesCompanion.insert(
                      ownerId: owner,
                      photoId: photo.id,
                      payload: jsonEncode({
                        'photo_sha256': photo.localProcessedSha256,
                        ...pose.toJson(),
                      }),
                    ),
                  );
            }
            linked = photo;
          },
        );
        if (started == null || linked == null) {
          throw const _PlaceRejected(FishingPlacePhotoStatus.unavailable);
        }
        final photo = linked!;
        if (!await repository.cameraReceiptCurrent(owner, camera)) {
          throw const _PlaceRejected(
            FishingPlacePhotoStatus.referencesUnavailable,
          );
        }
        await _guard(owner, captured, generation);
        return FishingPlaceCaptureResult(
          FishingPlacePhotoStatus.captured,
          session: started.session,
          photo: photo,
          sessionCreated: started.created,
        );
      });
      repository.consumeCameraReceipt(camera);
      return result;
    } on _PlaceRejected catch (error) {
      return FishingPlaceCaptureResult(error.status);
    } on Object {
      return const FishingPlaceCaptureResult(
        FishingPlacePhotoStatus.unavailable,
      );
    } finally {
      await native?.removeTemporaryFile();
    }
  }

  Future<bool> saveAlignment(
    FishingPlacePhoto photo,
    FishingPhotoAlignment alignment,
  ) async {
    final owner = photo.ownerId;
    final captured = epoch();
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        await _guard(owner, captured, generation);
        final row =
            await (db.select(db.fishingPlacePhotos)..where(
                  (r) => r.ownerId.equals(owner) & r.id.equals(photo.id),
                ))
                .getSingleOrNull();
        final linked = row == null ? null : _decode(row);
        if (linked == null ||
            linked.deleted ||
            linked.localProcessedSha256 != photo.localProcessedSha256 ||
            linked.sessionId != photo.sessionId ||
            await _session(owner, photo.sessionId) == null) {
          return false;
        }
        final poses = db.fishingCameraPoses;
        final previous =
            await (db.select(poses)..where(
                  (pose) =>
                      pose.ownerId.equals(owner) &
                      pose.photoId.equals(photo.id),
                ))
                .getSingleOrNull();
        if (previous != null) {
          final payload = catchObject(jsonDecode(previous.payload));
          if (payload['photo_sha256'] == photo.localProcessedSha256 &&
              payload['alignment'] == null) {
            return false;
          }
        }
        await db
            .into(poses)
            .insertOnConflictUpdate(
              FishingCameraPosesCompanion.insert(
                ownerId: owner,
                photoId: photo.id,
                payload: jsonEncode({
                  'photo_sha256': photo.localProcessedSha256,
                  'alignment': alignment.toJson(),
                }),
              ),
            );
        await _guard(owner, captured, generation);
        return true;
      });
    } on _PlaceRejected {
      return false;
    }
  }

  Future<FishingPlaceCaptureResult> attachExisting(
    String owner,
    String sessionId, {
    required String mediaId,
    String? photoId,
  }) async {
    final captured = epoch();
    if (_closed) {
      return const FishingPlaceCaptureResult(
        FishingPlacePhotoStatus.unavailable,
      );
    }
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        await _guard(owner, captured, generation);
        final session = await _session(owner, sessionId);
        if (session == null) {
          throw const _PlaceRejected(FishingPlacePhotoStatus.unavailable);
        }
        final duplicate =
            await (db.select(db.fishingPlacePhotos)..where(
                  (r) =>
                      r.ownerId.equals(owner) &
                      r.sessionId.equals(sessionId) &
                      r.mediaId.equals(mediaId) &
                      r.deleted.equals(false),
                ))
                .get();
        if (duplicate.isNotEmpty) {
          final old = _decode(duplicate.first);
          if (old == null) {
            throw const _PlaceRejected(FishingPlacePhotoStatus.unavailable);
          }
          return FishingPlaceCaptureResult(
            FishingPlacePhotoStatus.captured,
            session: session,
            photo: old,
          );
        }
        final binding = await _photo(owner, mediaId);
        final id = photoId ?? const Uuid().v4();
        final old =
            await (db.select(db.fishingPlacePhotos)
                  ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
                .getSingleOrNull();
        if (old != null) {
          throw const _PlaceRejected(FishingPlacePhotoStatus.conflict);
        }
        final photo = FishingPlacePhoto(
          ownerId: owner,
          id: id,
          sessionId: sessionId,
          mediaId: mediaId,
          version: 1,
          localProcessedSha256: binding.localProcessedSha256,
          canonicalSourceSha256: binding.canonicalSourceSha256,
          linkedAt: clock().toUtc(),
          source: 'gallery',
        );
        await _write(photo);
        await _guard(owner, captured, generation);
        return FishingPlaceCaptureResult(
          FishingPlacePhotoStatus.captured,
          session: session,
          photo: photo,
        );
      });
    } on _PlaceRejected catch (error) {
      return FishingPlaceCaptureResult(error.status);
    } on FormatException {
      return const FishingPlaceCaptureResult(
        FishingPlacePhotoStatus.referencesUnavailable,
      );
    }
  }

  Future<FishingPlaceCaptureResult> deleteLink(
    String owner,
    String sessionId,
    String photoId, {
    required int baseVersion,
  }) async {
    final captured = epoch();
    if (_closed) {
      return const FishingPlaceCaptureResult(
        FishingPlacePhotoStatus.unavailable,
      );
    }
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        await _guard(owner, captured, generation);
        final session = await _session(owner, sessionId);
        if (session == null) {
          throw const _PlaceRejected(FishingPlacePhotoStatus.unavailable);
        }
        final row =
            await (db.select(db.fishingPlacePhotos)..where(
                  (r) =>
                      r.ownerId.equals(owner) &
                      r.id.equals(photoId) &
                      r.sessionId.equals(sessionId),
                ))
                .getSingleOrNull();
        final old = row == null ? null : _decode(row);
        if (old == null) {
          throw const _PlaceRejected(FishingPlacePhotoStatus.unavailable);
        }
        if (old.version != baseVersion) {
          throw const _PlaceRejected(FishingPlacePhotoStatus.conflict);
        }
        if (old.deleted) {
          return FishingPlaceCaptureResult(
            FishingPlacePhotoStatus.captured,
            session: session,
            photo: old,
          );
        }
        final photo = FishingPlacePhoto.fromJson(
          old.toJson()
            ..['deleted'] = true
            ..['version'] = old.version + 1,
        );
        await _write(photo);
        await _guard(owner, captured, generation);
        return FishingPlaceCaptureResult(
          FishingPlacePhotoStatus.captured,
          session: session,
          photo: photo,
        );
      });
    } on _PlaceRejected catch (error) {
      return FishingPlaceCaptureResult(error.status);
    }
  }
}
