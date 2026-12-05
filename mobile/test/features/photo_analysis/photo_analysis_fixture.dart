import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/photo_analysis/data/photo_analysis_repository.dart';
import 'package:image_picker/image_picker.dart';

import '../media/media_fixture.dart';
import '../media/media_repository_test.dart' show FakeProcessor;

const photoOwner = '00000000-0000-4000-8000-000000000001';
const photoOperation = '00000000-0000-4000-8000-000000000055';

class PhotoAnalysisFixture {
  new();
  late final AppDatabase db;
  late final MediaVault vault;
  late final Directory directory;
  late final MediaRepository media;
  late final PhotoAnalysisRepository analysis;
  late final String mediaId;
  late final String sourceSha;
  late final FishingPlacePhoto photo;
  late final Dio dio;
  MediaOwnerContext access = const MediaOwnerContext(
    ownerId: photoOwner,
    cloudAllowed: true,
    sessionEpoch: 1,
  );
  final postedKeys = <String>[];
  final postedBodies = <Object?>[];
  int gets = 0;
  bool uncertain = false;
  bool disabled = false;
  bool wrongSource = false;
  bool invalidGet = false;
  Map<String, Object?> Function(Map<String, Object?>)? transform;
  Completer<void>? postWait;
  Completer<void>? postEntered;
  Future<void> prepare() async {
    db = AppDatabase(NativeDatabase.memory());
    vault = MediaVault(NativeDatabase.memory());
    directory = Directory.systemTemp.createTempSync('recognition-fixture-');
    dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          if (request.path == '/photo-analysis') {
            postedKeys.add(request.headers['Idempotency-Key']! as String);
            postedBodies.add(request.data);
            postEntered?.complete();
            await postWait?.future;
            if (uncertain) {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.connectionError,
                ),
              );
              return;
            }
            if (disabled) {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.badResponse,
                  response: Response<Object?>(
                    requestOptions: request,
                    statusCode: 503,
                    data: {
                      'type': 'about:blank',
                      'title': 'Unavailable',
                      'status': 503,
                      'code': 'ai_provider_unavailable',
                    },
                  ),
                ),
              );
              return;
            }
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                statusCode: 202,
                data: {'data': operation(false)},
              ),
            );
          } else if (request.path == '/operations/$photoOperation') {
            gets++;
            if (invalidGet) {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.badResponse,
                  response: Response<Object?>(
                    requestOptions: request,
                    statusCode: 502,
                    data: {
                      'type': 'about:blank',
                      'title': 'Invalid analysis response',
                      'status': 502,
                      'code': 'ai_response_invalid',
                    },
                  ),
                ),
              );
              return;
            }
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                statusCode: 200,
                data: {'data': operation(true)},
              ),
            );
          } else {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.cancel,
              ),
            );
          }
        },
      ),
    );
    media = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: MediaFiles(root: () async => directory),
      processor: FakeProcessor(),
      picker: ImagePicker(),
    );
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': photoOwner, 'email_verified': true}),
          ),
        );
    final source = File('${directory.path}/synthetic.jpg');
    await source.writeAsBytes(cleanPhotoFixture());
    mediaId = await media.importPicked(
      photoOwner,
      MediaPurpose.waterbody,
      XFile(source.path),
    );
    final asset = (await media.read(photoOwner, mediaId))!;
    sourceSha = asset.processed!.sha256;
    await media.applyRemoteMetadata(photoOwner, mediaId, '1', {
      'id': mediaId,
      'purpose': 'waterbody',
      'visibility': 'private',
      'version': '1',
      'created_at': '2026-12-02T12:00:00Z',
      'updated_at': '2026-12-02T12:00:00Z',
      'upload_manifest': {
        'purpose': 'waterbody',
        'processed_sha256': asset.processed!.sha256,
        'thumbnail_sha256': asset.thumbnail!.sha256,
      },
      'variants': [
        for (final entry in {
          'processed': asset.processed!,
          'thumbnail': asset.thumbnail!,
        }.entries)
          {
            'variant': entry.key,
            'mime_type': entry.value.mime,
            'bytes': entry.value.bytes.toString(),
            'width': entry.value.width,
            'height': entry.value.height,
            'sha256': entry.value.sha256,
          },
      ],
    });
    photo = FishingPlacePhoto(
      ownerId: photoOwner,
      id: '00000000-0000-4000-8000-000000000033',
      sessionId: '00000000-0000-4000-8000-000000000022',
      mediaId: mediaId,
      version: 1,
      localProcessedSha256: sourceSha,
      linkedAt: DateTime.utc(2026, 12, 3),
      source: 'camera',
    );
    await db
        .into(db.fishingSessions)
        .insert(
          FishingSessionsCompanion.insert(
            ownerId: photoOwner,
            id: photo.sessionId,
            status: 'active',
            payload: '{}',
            version: 1,
            startedAt: DateTime.utc(2026, 12, 3),
          ),
        );
    await db
        .into(db.fishingPlacePhotos)
        .insert(
          FishingPlacePhotosCompanion.insert(
            ownerId: photoOwner,
            id: photo.id,
            sessionId: photo.sessionId,
            mediaId: mediaId,
            version: 1,
            deleted: false,
            payload: jsonEncode(photo.toJson()),
          ),
        );
    analysis = PhotoAnalysisRepository(
      db,
      ApiClient(dio),
      media,
      context: () => access,
    );
  }

  Map<String, Object?> operation(bool complete) => {
    'id': photoOperation,
    'type': 'ai.photo_analysis',
    'status': complete ? 'succeeded' : 'pending',
    'error': null,
    'result': complete ? (transform?.call(result()) ?? result()) : null,
  };
  Map<String, Object?> result() => {
    'media_id': mediaId,
    'source_sha256': wrongSource ? '0' * 64 : sourceSha,
    'task_version': 'test/v1',
    'checked_at': '2026-12-03T12:00:00Z',
    'warnings': <Object?>[],
    'quota_units': 1,
    'grid': 'frame-grid-3x3/v1',
    'analysis': {
      'schema_version': 'ai-place-photo-analysis-output/v1',
      'task_type': 'PHOTO_ANALYSIS',
      'status': 'partial',
      'data_quality': 'partial',
      'missing_data': ['camera_metadata'],
      'valid_until': null,
      'fact_claims': <Object?>[],
      'recommendations': <Object?>[],
      'findings': [
        {
          'kind': 'observation',
          'cells': ['A1', 'B1'],
          'text': 'Reeds are visible.',
          'confidence': 0.7,
        },
        {
          'kind': 'assumption',
          'cells': ['C3'],
          'text': 'Shelter may be present.',
          'confidence': null,
        },
      ],
    },
  };
  Future<void> close() async {
    analysis.dispose();
    media.dispose();
    dio.close(force: true);
    await vault.close();
    await db.close();
    directory.deleteSync(recursive: true);
  }
}
