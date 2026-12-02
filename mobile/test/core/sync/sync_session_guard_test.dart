import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/profile/data/profile_sync_handler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final nextAccount in ['original', 'different']) {
    test(
      'late pull cannot repopulate data after re-entry as $nextAccount',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
        final started = Completer<void>();
        final release = Completer<void>();
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': 'original'}),
              ),
            );
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              started.complete();
              await release.future;
              handler.resolve(
                Response<Map<String, Object?>>(
                  requestOptions: request,
                  statusCode: 200,
                  data: {
                    'data': {
                      'cursor': '999',
                      'has_more': false,
                      'changes': [
                        {
                          'entity': 'profile',
                          'id': 'original',
                          'version': 1,
                          'deleted': false,
                          'data': {
                            'public_id': 'PRIVATE',
                            'fishing_methods': <String>[],
                          },
                        },
                      ],
                    },
                  },
                ),
              );
            },
          ),
        );
        final engine = SyncEngine(
          db: db,
          api: SyncApi(ApiClient(dio)),
          queue: SyncQueue(db),
          handlers: [ProfileSyncHandler(db)],
          guardSession: true,
        );
        final run = engine.sync();
        await started.future;
        await db.clearAll();
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': nextAccount}),
              ),
            );
        release.complete();
        await run;
        expect(await db.select(db.profiles).get(), isEmpty);
        expect(
          await (db.select(
            db.syncState,
          )..where((r) => r.key.equals(SyncEngine.cursorKey))).get(),
          isEmpty,
        );
        dio.close(force: true);
        await db.close();
      },
    );
  }
  test(
    'a new account joining an old run receives its own guarded pull',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
      final started = Completer<void>();
      final release = Completer<void>();
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': 'first'}),
            ),
          );
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            calls++;
            if (calls == 1) {
              started.complete();
              await release.future;
            }
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'data': {
                    'cursor': calls == 1 ? 'old' : 'new',
                    'has_more': false,
                    'changes': <Object?>[],
                  },
                },
              ),
            );
          },
        ),
      );
      final engine = SyncEngine(
        db: db,
        api: SyncApi(ApiClient(dio)),
        queue: SyncQueue(db),
        handlers: [ProfileSyncHandler(db)],
        guardSession: true,
      );
      final first = engine.sync();
      await started.future;
      await db.clearAll();
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': 'second'}),
            ),
          );
      final second = engine.sync();
      release.complete();
      await Future.wait([first, second]);
      expect(calls, 2);
      expect(
        (await (db.select(
          db.syncState,
        )..where((r) => r.key.equals(SyncEngine.cursorKey))).getSingle()).value,
        'new',
      );
      dio.close(force: true);
      await db.close();
    },
  );
  test(
    'an account metadata refresh does not cancel its own pending pull',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
      final started = Completer<void>();
      final release = Completer<void>();
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': 'same', 'nickname': 'old'}),
            ),
          );
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            started.complete();
            await release.future;
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'data': {
                    'cursor': 'accepted',
                    'has_more': false,
                    'changes': <Object?>[],
                  },
                },
              ),
            );
          },
        ),
      );
      final engine = SyncEngine(
        db: db,
        api: SyncApi(ApiClient(dio)),
        queue: SyncQueue(db),
        handlers: [ProfileSyncHandler(db)],
        guardSession: true,
      );
      final run = engine.sync();
      await started.future;
      await db
          .into(db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': 'same', 'nickname': 'new'}),
            ),
          );
      release.complete();
      await run;
      expect(
        (await (db.select(db.syncState)
                  ..where((r) => r.key.equals(SyncEngine.cursorKey)))
                .getSingleOrNull())
            ?.value,
        'accepted',
      );
      dio.close(force: true);
      await db.close();
    },
  );
}
