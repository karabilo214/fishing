import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/tackle_media_worker.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

const owner = '11111111-1111-4111-8111-111111111111';
const photo = '22222222-2222-4222-8222-222222222222';
const gear = '33333333-3333-4333-8333-333333333333';
class MockMedia extends Mock implements MediaRepository;
MediaAsset asset({bool remote = false}) => MediaAsset(
  id: photo,
  ownerId: owner,
  purpose: MediaPurpose.tackle,
  state: MediaAssetState.ready,
  createdAt: DateTime.utc(2026),
  originalPath: '$photo/original.source',
  keepOriginal: true,
  remote: remote ? {'id': photo, 'version': '1'} : null,
);

void main() {
  late AppDatabase db;
  late MockMedia media;
  late MediaOwnerContext access;
  late TackleMediaWorker worker;
  var readySignals = 0;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    media = MockMedia();
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 1,
    );
    readySignals = 0;
    worker = TackleMediaWorker(
      db: db,
      media: media,
      context: () => access,
      onReady: () => readySignals++,
    );
  });
  tearDown(() => db.close());
  Future<void> intent(String action, String state) => db
      .into(db.tackleMediaIntents)
      .insert(
        TackleMediaIntentsCompanion.insert(
          id: 'intent',
          ownerId: owner,
          tackleId: gear,
          action: action,
          photoIds: jsonEncode([photo]),
          payload: '{}',
          state: state,
          createdAt: DateTime.utc(2026),
        ),
      );
  test(
    'upload intent survives until canonical server metadata is available',
    () async {
      await intent('upload', 'pending');
      var current = asset();
      var queued = 0;
      when(() => media.read(owner, photo)).thenAnswer((_) async => current);
      when(() => media.uploadStatus(owner, photo))
          .thenAnswer((_) async => null);
      when(() => media.enqueueUpload(owner, photo)).thenAnswer((_) async {
        queued++;
      });
      await worker.runOnce();
      expect(queued, 1);
      expect(await db.select(db.tackleMediaIntents).get(), hasLength(1));
      expect(readySignals, 0);
      current = asset(remote: true);
      await worker.runOnce();
      expect(queued, 1);
      expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
      expect(readySignals, 1);
    },
  );
  test('saved upload consent cannot reset a manually paused job', () async {
    await intent('upload', 'pending');
    when(() => media.read(owner, photo)).thenAnswer((_) async => asset());
    when(() => media.uploadStatus(owner, photo))
        .thenAnswer((_) async => {'state': 'paused'});
    await worker.runOnce();
    verifyNever(() => media.enqueueUpload(owner, photo));
    expect(await db.select(db.tackleMediaIntents).get(), hasLength(1));
  });
  test(
    'owner change after reading a photo cannot enqueue or consume intent',
    () async {
      await intent('upload', 'pending');
      when(() => media.read(owner, photo)).thenAnswer((_) async {
        access = const MediaOwnerContext.none();
        return asset();
      });
      when(() => media.uploadStatus(owner, photo))
          .thenAnswer((_) async => null);
      await worker.runOnce();
      verifyNever(() => media.enqueueUpload(owner, photo));
      expect(await db.select(db.tackleMediaIntents).get(), hasLength(1));
    },
  );
  test(
    'deletion waits for the server and preserves locally shared originals',
    () async {
      await intent('delete', 'awaiting_server');
      await worker.runOnce();
      verifyNever(() => media.deleteLocalPhoto(owner, photo));
      await db.customStatement("UPDATE tackle_media_intents SET state='ready'");
      final item = TackleItem(
        id: gear,
        ownerId: owner,
        data: const {
          'category': 'rods',
          'name': 'Fixture',
          'photo_ids': [photo],
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        },
      );
      await db
          .into(db.tackleItems)
          .insert(
            TackleItemsCompanion.insert(
              ownerId: owner,
              id: gear,
              payload: jsonEncode(item.toJson()),
              updatedAt: DateTime.utc(2026),
            ),
          );
      await worker.runOnce();
      verifyNever(() => media.deleteLocalPhoto(owner, photo));
      expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
    },
  );
  test(
    'unlink failure retains a durable intent and a safe error code',
    () async {
      await intent('delete', 'ready');
      var fail = true;
      when(() => media.deleteLocalPhoto(owner, photo)).thenAnswer((_) async {
        if (fail) throw const FileSystemException('PRIVATE_PATH_CANARY');
      });
      await worker.runOnce();
      final row = await db.select(db.tackleMediaIntents).getSingle();
      expect(row.payload, contains('tackle_media_pending'));
      expect(row.payload, isNot(contains('PRIVATE_PATH_CANARY')));
      fail = false;
      await worker.runOnce();
      expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
      verify(() => media.deleteLocalPhoto(owner, photo)).called(2);
    },
  );
  test(
    'pending cloud deletion retries through tackle before local unlink',
    () async {
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': owner}),
            ),
          );
      await intent('delete', 'awaiting_media');
      await db.customStatement('UPDATE tackle_media_intents SET payload = ?', [
        jsonEncode({'base_version': 1}),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
      addTearDown(() => dio.close(force: true));
      when(() => media.api).thenReturn(ApiClient(dio));
      var complete = false;
      var calls = 0;
      var unlinked = 0;
      when(() => media.deleteLocalPhoto(owner, photo)).thenAnswer((_) async {
        unlinked++;
      });
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            calls++;
            expect(request.method, 'DELETE');
            expect(request.path, '/tackle/$gear');
            final body = request.data! as Map<String, Object?>;
            expect(body['delete_photo_ids'], [photo]);
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                data: {
                  'data': {
                    'deleted': true,
                    'version': 1,
                    'deleted_photo_ids': complete ? [photo] : <String>[],
                    'retained_photo_ids': <String>[],
                    'pending_photo_ids': complete ? <String>[] : [photo],
                  },
                },
              ),
            );
          },
        ),
      );
      var now = DateTime.utc(2026);
      final retryWorker = TackleMediaWorker(
        db: db,
        media: media,
        context: () => access,
        clock: () => now,
      );
      await retryWorker.runOnce();
      expect(calls, 1);
      expect(unlinked, 0);
      expect(
        (await db.select(db.tackleMediaIntents).getSingle()).state,
        'awaiting_media',
      );
      await retryWorker.runOnce();
      expect(calls, 1);
      now = now.add(const Duration(seconds: 31));
      complete = true;
      await retryWorker.runOnce();
      expect(calls, 2);
      expect(unlinked, 1);
      expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
    },
  );
  test(
    'late cloud deletion response cannot consume a new session intent',
    () async {
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': owner}),
            ),
          );
      await intent('delete', 'awaiting_media');
      await db.customStatement('UPDATE tackle_media_intents SET payload = ?', [
        jsonEncode({'base_version': 1}),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
      addTearDown(() => dio.close(force: true));
      when(() => media.api).thenReturn(ApiClient(dio));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            access = const MediaOwnerContext(
              ownerId: owner,
              cloudAllowed: true,
              sessionEpoch: 2,
            );
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                data: {
                  'data': {
                    'deleted': true,
                    'version': 1,
                    'deleted_photo_ids': [photo],
                    'retained_photo_ids': <String>[],
                    'pending_photo_ids': <String>[],
                  },
                },
              ),
            );
          },
        ),
      );
      await worker.runOnce();
      verifyNever(() => media.deleteLocalPhoto(owner, photo));
      expect(
        (await db.select(db.tackleMediaIntents).getSingle()).state,
        'awaiting_media',
      );
    },
  );
  test('a replaced attachment intent cannot enqueue its old photo', () async {
    await intent('upload', 'pending');
    when(() => media.read(owner, photo)).thenAnswer((_) async {
      await db.delete(db.tackleMediaIntents).go();
      return asset();
    });
    when(() => media.uploadStatus(owner, photo)).thenAnswer((_) async => null);
    when(() => media.enqueueUpload(owner, photo)).thenAnswer((_) async {});
    await worker.runOnce();
    verifyNever(() => media.enqueueUpload(owner, photo));
    expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
  });
}
