import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/network/problem_details.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final photoAnalysisRepositoryProvider = Provider<PhotoAnalysisRepository>((
  ref,
) {
  final repository = PhotoAnalysisRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
    ref.watch(mediaRepositoryProvider),
    context: () => ref.read(mediaOwnerContextProvider),
    synchronize: () async {
      await ref.read(syncEngineProvider).sync();
    },
  );
  ref
    ..listen(mediaOwnerContextProvider, (old, next) {
      if (old?.ownerId != next.ownerId ||
          old?.sessionEpoch != next.sessionEpoch ||
          old?.cloudAllowed != next.cloudAllowed) {
        repository.invalidate();
      }
    })
    ..onDispose(repository.dispose);
  return repository;
});
// The explicit family arguments define the provider type.
// ignore: specify_nonobvious_property_types
final photoAnalysesProvider = StreamProvider.autoDispose
    .family<List<SavedPlacePhotoAnalysis>, String>((ref, owner) {
      ref.watch(mediaOwnerContextProvider);
      return ref.watch(photoAnalysisRepositoryProvider).watchAll(owner);
    });

// The explicit family arguments define the provider type.
// ignore: specify_nonobvious_property_types
final photoAnalysisAllowedProvider = StreamProvider.autoDispose
    .family<bool, String>((ref, owner) {
      ref.watch(mediaOwnerContextProvider);
      final repository = ref.watch(photoAnalysisRepositoryProvider);
      final access = ref.read(mediaOwnerContextProvider);
      final generation = repository._generation;
      return (repository.db.select(repository.db.syncState)
            ..where((row) => row.key.isIn(['account', 'session_ending'])))
          .watch()
          .asyncMap(
            (_) => repository.allowed(owner, access.sessionEpoch, generation),
          );
    });

class PhotoAnalysisRepository {
  new(this.db, this.api, this.media, {required this.context, this.synchronize});
  final AppDatabase db;
  final ApiClient api;
  final MediaRepository media;
  final MediaOwnerContext Function() context;
  final Future<void> Function()? synchronize;
  final Set<CancelToken> _tokens = {};
  final Set<String> _busy = {};
  int _generation = 0;
  bool _closed = false;

  void invalidate() {
    _generation++;
    for (final token in _tokens) {
      token.cancel();
    }
    _tokens.clear();
  }

  void dispose() {
    _closed = true;
    invalidate();
  }

  bool valid(String owner, int epoch, int generation) =>
      !_closed &&
      generation == _generation &&
      context().ownerId == owner &&
      context().sessionEpoch == epoch &&
      context().cloudAllowed;
  Future<bool> allowed(String owner, int epoch, int generation) async {
    if (!valid(owner, epoch, generation)) return false;
    final rows = await (db.select(
      db.syncState,
    )..where((row) => row.key.isIn(['account', 'session_ending']))).get();
    if (!valid(owner, epoch, generation) ||
        rows.any((row) => row.key == 'session_ending')) {
      return false;
    }
    final account = rows.where((row) => row.key == 'account').firstOrNull;
    if (account == null) return false;
    try {
      final value = jsonDecode(account.value) as Map<String, Object?>;
      return value['id'] == owner && value['email_verified'] == true;
    } on Object {
      return false;
    }
  }

  SavedPlacePhotoAnalysis? decode(PhotoAnalysisRow row) {
    try {
      return SavedPlacePhotoAnalysis.fromJson(
        row.id,
        row.ownerId,
        jsonDecode(row.payload) as Map<String, Object?>,
      );
    } on Object {
      return null;
    }
  }

  Stream<List<SavedPlacePhotoAnalysis>> watchAll(String owner) {
    final epoch = context().sessionEpoch;
    final generation = _generation;
    return (db.select(db.photoAnalyses)
          ..where((row) => row.ownerId.equals(owner))
          ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]))
        .watch()
        .asyncMap(
          (rows) async => await allowed(owner, epoch, generation)
              ? [
                  for (final row in rows)
                    if (decode(row) case final SavedPlacePhotoAnalysis saved)
                      saved,
                ]
              : [],
        );
  }

  Future<SavedPlacePhotoAnalysis?> read(String owner, String id) async {
    final epoch = context().sessionEpoch;
    final generation = _generation;
    if (!await allowed(owner, epoch, generation)) return null;
    final row =
        await (db.select(db.photoAnalyses)
              ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
            .getSingleOrNull();
    return row != null && valid(owner, epoch, generation) ? decode(row) : null;
  }

  Future<String?> sourceSha(String owner, String id) async {
    final asset = await media.read(owner, id);
    if (asset == null ||
        asset.state != MediaAssetState.ready ||
        asset.remoteDeleted ||
        asset.remote?['id'] != id) {
      return null;
    }
    final variants = asset.remote?['variants'];
    if (variants is! List<Object?>) return null;
    for (final variant in variants) {
      if (variant is Map<String, Object?> &&
          variant['variant'] == 'processed') {
        final hash = variant['sha256'];
        if (hash is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
          return hash;
        }
      }
    }
    return null;
  }

  Future<bool> sourceCurrent(SavedPlacePhotoAnalysis saved) async {
    if (saved.liveSession) {
      final active =
          await (db.select(db.fishingSessions)..where(
                (row) =>
                    row.ownerId.equals(saved.owner) &
                    row.id.equals(saved.sessionId) &
                    row.status.equals('active'),
              ))
              .getSingleOrNull();
      if (active == null) return false;
    }
    final photoId = saved.photoLinkId;
    final mediaId = saved.mediaId;
    if (photoId == null || mediaId == null) {
      return saved.liveSession && photoId == null && mediaId == null;
    }
    final link =
        await (db.select(db.fishingPlacePhotos)..where(
              (row) => row.ownerId.equals(saved.owner) & row.id.equals(photoId),
            ))
            .getSingleOrNull();
    if (link == null ||
        link.deleted ||
        link.version != saved.photoLinkVersion ||
        link.sessionId != saved.sessionId ||
        link.mediaId != saved.mediaId) {
      return false;
    }
    final photo = FishingPlacePhoto.fromJson(
      jsonDecode(link.payload) as Map<String, Object?>,
    );
    if (photo.deleted ||
        photo.ownerId != saved.owner ||
        photo.id != saved.photoLinkId ||
        photo.mediaId != saved.mediaId ||
        photo.sessionId != saved.sessionId ||
        photo.version != saved.photoLinkVersion ||
        photo.localProcessedSha256 != saved.localSha256) {
      return false;
    }
    final asset = await media.read(saved.owner, mediaId);
    return asset?.processed?.sha256 == saved.localSha256 &&
        await sourceSha(saved.owner, mediaId) == saved.sourceSha256;
  }

  Future<void> store(
    SavedPlacePhotoAnalysis saved,
    int epoch,
    int generation, {
    bool create = false,
  }) => db.transaction(() async {
    if (!await allowed(saved.owner, epoch, generation)) return;
    if (!create) {
      final existing =
          await (db.select(db.photoAnalyses)..where(
                (row) =>
                    row.ownerId.equals(saved.owner) & row.id.equals(saved.id),
              ))
              .getSingleOrNull();
      if (existing == null) return;
    }
    if (saved.result != null && !await sourceCurrent(saved)) return;
    await db
        .into(db.photoAnalyses)
        .insertOnConflictUpdate(
          PhotoAnalysesCompanion.insert(
            ownerId: saved.owner,
            id: saved.id,
            payload: jsonEncode(saved.toJson()),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
    if (!valid(saved.owner, epoch, generation)) {
      throw const FormatException('Analysis session changed.');
    }
  });
  Future<String?> start(
    FishingPlacePhoto? photo,
    String language, {
    String? waterbodyId,
    CastingPhotoInput? casting,
    List<FramePoint>? frameWaterPoints,
    List<PhotoActivityIndex> activity = const [],
    String? activeSessionId,
    List<PhotoDepthBand> depthBands = const [],
    GridPoint? forecastPoint,
    String? targetSpecies,
  }) async {
    final access = context();
    final owner = access.ownerId;
    final sessionId = activeSessionId ?? photo?.sessionId;
    final scope = 'start:$owner:$sessionId:${photo?.id}';
    if (_closed ||
        owner == null ||
        sessionId == null ||
        (photo != null &&
            (owner != photo.ownerId || photo.sessionId != sessionId)) ||
        !_busy.add(scope)) {
      return null;
    }
    final generation = _generation;
    try {
      if (!await allowed(owner, access.sessionEpoch, generation)) return null;
      final hash = photo == null ? null : await sourceSha(owner, photo.mediaId);
      if ((photo != null && hash == null) ||
          !valid(owner, access.sessionEpoch, generation)) {
        return null;
      }
      final rows = await (db.select(
        db.photoAnalyses,
      )..where((r) => r.ownerId.equals(owner))).get();
      final pending = [
        for (final row in rows)
          if (decode(row) case final SavedPlacePhotoAnalysis value)
            if (value.photoLinkId == photo?.id &&
                value.photoLinkVersion == photo?.version &&
                value.mediaId == photo?.mediaId &&
                value.sessionId == sessionId &&
                value.liveSession == (activeSessionId != null) &&
                value.language == language &&
                value.waterbodyId == waterbodyId &&
                value.sourceSha256 == hash &&
                value.targetSpecies == targetSpecies &&
                value.pending)
              value,
      ];
      final saved =
          pending.firstOrNull ??
          SavedPlacePhotoAnalysis(
            id: const Uuid().v4(),
            owner: owner,
            mediaId: photo?.mediaId,
            sourceSha256: hash,
            localSha256: photo?.localProcessedSha256,
            language: language,
            phase: 'waiting',
            photoLinkId: photo?.id,
            photoLinkVersion: photo?.version,
            sessionId: sessionId,
            waterbodyId: waterbodyId,
            casting: casting,
            frameWaterPoints: photo == null || casting != null
                ? null
                : frameWaterPoints,
            activity: activity,
            includePriorities: true,
            includePointReasons: photo != null,
            includePointTactics: photo != null,
            targetSpecies: targetSpecies,
            liveSession: activeSessionId != null,
            depthBands: depthBands,
            forecastPoint: forecastPoint == null
                ? null
                : GridPoint.rounded(
                    forecastPoint.latitude,
                    forecastPoint.longitude,
                  ),
          );
      if (!await sourceCurrent(saved) ||
          !valid(owner, access.sessionEpoch, generation)) {
        return null;
      }
      if (pending.isEmpty) {
        await store(saved, access.sessionEpoch, generation, create: true);
      }
      if (!valid(owner, access.sessionEpoch, generation)) return null;
      await submit(owner, saved.id);
      return saved.id;
    } finally {
      _busy.remove(scope);
    }
  }

  Future<void> submit(String owner, String id) =>
      _send(owner, id, allowPost: true);
  Future<void> poll(String owner, String id) =>
      _send(owner, id, allowPost: false);
  Future<void> _send(String owner, String id, {required bool allowPost}) async {
    if (_closed || !_busy.add(id)) return;
    final epoch = context().sessionEpoch;
    final generation = _generation;
    final token = CancelToken();
    _tokens.add(token);
    SavedPlacePhotoAnalysis? saved;
    String? responseOperationId;
    try {
      saved = await read(owner, id);
      if (saved == null ||
          !saved.pending ||
          saved.operationId == null && !allowPost) {
        return;
      }
      if (!await allowed(owner, epoch, generation)) return;
      if (!await sourceCurrent(saved)) {
        await store(
          saved.update(
            phase: 'failed',
            errorCode: 'recognition_source_unavailable',
          ),
          epoch,
          generation,
        );
        return;
      }
      if (saved.liveSession && saved.operationId == null) {
        await synchronize?.call();
        if (!await allowed(owner, epoch, generation) ||
            !await sourceCurrent(saved)) {
          return;
        }
      }
      if (!valid(owner, epoch, generation)) return;
      final options = Options(
        followRedirects: false,
        headers: {
          'X-Account-Scope': sha256.convert(utf8.encode(owner)).toString(),
          if (saved.operationId == null) 'Idempotency-Key': saved.id,
          if (saved.operationId == null && saved.includePointReasons)
            'X-Casting-Point-Reasons': saved.includePointTactics ? '2' : '1',
        },
      );
      final response = saved.operationId == null
          ? await api.dio.post<Map<String, Object?>>(
              '/photo-analysis',
              data: {
                if (saved.mediaId != null) 'media_id': saved.mediaId,
                if (saved.liveSession) 'session_id': saved.sessionId,
                if (saved.forecastPoint case final point?)
                  'forecast_point': {
                    'latitude': point.latitude,
                    'longitude': point.longitude,
                  },
                if (saved.depthBands.isNotEmpty)
                  'depth_bands': saved.depthBands
                      .map((band) => band.toJson())
                      .toList(),
                'language': saved.language,
                if (saved.targetSpecies != null)
                  'target_species': saved.targetSpecies,
                'waterbody_id': saved.waterbodyId,
                if (saved.includePriorities) 'include_priorities': true,
                if (saved.activity.isNotEmpty)
                  'activity': saved.activity
                      .map((entry) => entry.toJson())
                      .toList(),
                if (saved.frameWaterPoints case final points?)
                  'frame_water_points': [
                    for (final point in points) [point.x, point.y],
                  ],
                if (saved.casting case final CastingPhotoInput casting)
                  'casting': casting.toJson(),
              },
              options: options,
              cancelToken: token,
            )
          : await api.dio.get<Map<String, Object?>>(
              '/operations/${saved.operationId}',
              options: options,
              cancelToken: token,
            );
      if (!await allowed(owner, epoch, generation)) return;
      if (!await sourceCurrent(saved)) {
        await store(
          saved.update(
            phase: 'failed',
            errorCode: 'recognition_source_unavailable',
          ),
          epoch,
          generation,
        );
        return;
      }
      if (!valid(owner, epoch, generation)) return;
      final data = response.data?['data'];
      if (data is! Map<String, Object?> ||
          data['type'] != 'ai.photo_analysis' ||
          data['id'] is! String ||
          !RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
              .hasMatch(data['id']! as String) ||
          !const [
            'pending',
            'running',
            'succeeded',
            'failed',
          ].contains(data['status'])) {
        throw const FormatException('Invalid analysis operation.');
      }
      if (saved.operationId != null && data['id'] != saved.operationId) {
        throw const FormatException('Foreign analysis operation.');
      }
      responseOperationId = data['id']! as String;
      final result = data['result'];
      if (data['status'] == 'succeeded') {
        if (result is! Map<String, Object?>) {
          throw const FormatException('Missing analysis.');
        }
        PlacePhotoAnswer.fromJson(
          result,
          mediaId: saved.mediaId,
          sourceSha256: saved.sourceSha256,
          casting: saved.casting,
          depthBands: saved.depthBands,
        );
      }
      final error = data['error'];
      await store(
        saved.update(
          phase: data['status']! as String,
          operationId: responseOperationId,
          errorCode: error is Map<String, Object?>
              ? error['code'] as String?
              : null,
          result: data['status'] == 'succeeded'
              ? result! as Map<String, Object?>
              : null,
        ),
        epoch,
        generation,
      );
    } on Object catch (error) {
      if (saved == null || !valid(owner, epoch, generation)) return;
      final failure = toAppFailure(error);
      final invalidResponse =
          (error is FormatException || error is TypeError) &&
          (saved.operationId != null || responseOperationId != null);
      final terminal =
          invalidResponse ||
          failure is ApiFailure &&
              const [
                'ai_provider_unavailable',
                'ai_response_invalid',
                'quota_exhausted',
                'email_not_verified',
                'forbidden',
                'not_found',
                'validation_failed',
                'idempotency_key_invalid',
                'idempotency_key_reused',
                'idempotency_key_required',
              ].contains(failure.code);
      await store(
        saved.update(
          phase: terminal
              ? 'failed'
              : saved.operationId == null
              ? 'uncertain'
              : saved.phase,
          operationId: saved.operationId ?? responseOperationId,
          errorCode: invalidResponse
              ? 'response_invalid'
              : failure is ApiFailure
              ? failure.code
              : 'network_unknown',
          result: saved.result,
        ),
        epoch,
        generation,
      );
    } finally {
      _tokens.remove(token);
      _busy.remove(id);
    }
  }
}
