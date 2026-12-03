import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:image_picker/image_picker.dart';

import '../media/media_fixture.dart';
import '../media/media_repository_test.dart' show FakeProcessor;

const recognitionOwner = '00000000-0000-4000-8000-000000000001';
const recognitionOperation = '00000000-0000-4000-8000-000000000055';

class RecognitionFixture {
  new();
  late final AppDatabase db;
  late final MediaVault vault;
  late final Directory directory;
  late final MediaRepository media;
  late final FishRecognitionRepository recognition;
  late final String mediaId;
  late final String sourceSha;
  late final Dio dio;
  MediaOwnerContext access = const MediaOwnerContext(
    ownerId: recognitionOwner,
    cloudAllowed: true,
    sessionEpoch: 1,
  );
  final postedKeys = <String>[];
  int gets = 0;
  bool uncertain = false;
  bool disabled = false;
  bool wrongSource = false;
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
          if (request.path == '/fish/recognize') {
            postedKeys.add(request.headers['Idempotency-Key']! as String);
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
          } else if (request.path == '/operations/$recognitionOperation') {
            gets++;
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
            value: jsonEncode({'id': recognitionOwner, 'email_verified': true}),
          ),
        );
    final source = File('${directory.path}/synthetic.jpg');
    await source.writeAsBytes(cleanPhotoFixture());
    mediaId = await media.importPicked(
      recognitionOwner,
      MediaPurpose.tackle,
      XFile(source.path),
    );
    final asset = (await media.read(recognitionOwner, mediaId))!;
    sourceSha = asset.processed!.sha256;
    await media.applyRemoteMetadata(recognitionOwner, mediaId, '1', {
      'id': mediaId,
      'purpose': 'tackle',
      'visibility': 'private',
      'version': '1',
      'created_at': '2026-12-02T12:00:00Z',
      'updated_at': '2026-12-02T12:00:00Z',
      'upload_manifest': {
        'purpose': 'tackle',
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
    recognition = FishRecognitionRepository(
      db,
      ApiClient(dio),
      media,
      context: () => access,
    );
  }

  Map<String, Object?> operation(bool complete) => {
    'id': recognitionOperation,
    'type': 'ai.fish_recognition',
    'status': complete ? 'succeeded' : 'pending',
    'error': null,
    'result': complete ? (transform?.call(result()) ?? result()) : null,
  };
  Map<String, Object?> result() => {
    'media_id': mediaId,
    'source_sha256': wrongSource ? '0' * 64 : sourceSha,
    'task_version': 'test/v1',
    'checked_at': '2026-12-02T12:00:00Z',
    'warnings': ['recognition_requires_confirmation'],
    'quota_units': 1,
    'resolved_species': {
      'catalogue_version': 'a' * 64,
      'identification': {
        'scientific_name': 'Esox lucius',
        'species_id': null,
        'match_status': 'unmatched',
      },
      'alternatives': <Object?>[],
    },
    'legality': {'status': 'unknown', 'reason': 'rules_unavailable'},
    'recognition': {
      'schema_version': 'ai-fish-recognition-output/v1',
      'task_type': 'FISH_RECOGNITION',
      'status': 'partial',
      'data_quality': 'partial',
      'missing_data': ['weight_kg'],
      'identification': {
        'scientific_name': 'Esox lucius',
        'confidence': 0.6,
        'visible_features': ['Visible body'],
      },
      'alternatives': <Object?>[],
      'length': {
        'lower_m': 0.2,
        'upper_m': 0.4,
        'confidence': null,
        'reason': 'Approximate',
      },
      'weight': null,
      'recommendations': [
        {
          'title': 'Visible lure',
          'reason': 'Confirm the visible equipment manually.',
          'confidence': 0.6,
          'warnings': ['The exact model is unknown.'],
        },
      ],
    },
  };
  Future<void> close() async {
    recognition.dispose();
    media.dispose();
    dio.close(force: true);
    await vault.close();
    await db.close();
    directory.deleteSync(recursive: true);
  }
}
