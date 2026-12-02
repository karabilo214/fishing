import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:flutter_test/flutter_test.dart';

class DependencyHandler implements SyncEntityHandler, SyncPushPrerequisite {
  new(this.entity, this.ready);
  @override
  final String entity;
  final bool Function() ready;
  @override
  Future<bool> canPush(OutboxData operation) async => ready();
  @override
  Future<void> applyRemote(SyncChange change) async {}
  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {}
  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async => null;
}

void main() {
  test(
    'more than a batch of waiting photos cannot starve another entity',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
      addTearDown(() async {
        dio.close(force: true);
        await db.close();
      });
      final queue = SyncQueue(db);
      for (var i = 0; i < 101; i++) {
        await queue.enqueueUpsert(
          entity: 'waiting',
          recordId: 'photo-$i',
          baseVersion: 0,
          data: {},
        );
      }
      await queue.enqueueUpsert(
        entity: 'independent',
        recordId: 'profile',
        baseVersion: 0,
        data: {},
      );
      final batches = <List<Map<String, Object?>>>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            if (request.method == 'POST') {
              final body = request.data! as Map<String, Object?>;
              final operations = (body['operations']! as List)
                  .cast<Map<String, Object?>>();
              batches.add(operations);
              handler.resolve(
                Response<Map<String, Object?>>(
                  requestOptions: request,
                  data: {
                    'data': {
                      'results': [
                        for (final op in operations)
                          {
                            'op_id': op['op_id'],
                            'status': 'applied',
                            'version': 1,
                            'record': <String, Object?>{},
                          },
                      ],
                    },
                  },
                ),
              );
            } else {
              handler.resolve(
                Response<Map<String, Object?>>(
                  requestOptions: request,
                  data: {
                    'data': {
                      'changes': <Object?>[],
                      'cursor': '0',
                      'has_more': false,
                    },
                  },
                ),
              );
            }
          },
        ),
      );
      var ready = false;
      final engine = SyncEngine(
        db: db,
        api: SyncApi(ApiClient(dio)),
        queue: queue,
        handlers: [
          DependencyHandler('waiting', () => ready),
          DependencyHandler('independent', () => true),
        ],
      );
      final first = await engine.sync();
      expect(first.pushed, 1);
      expect(batches.single.single['entity'], 'independent');
      final waiting = await db.select(db.outbox).get();
      expect(waiting, hasLength(101));
      expect(
        waiting.every(
          (row) => row.status == OutboxStatus.pending && row.attempts == 0,
        ),
        isTrue,
      );
      ready = true;
      final second = await engine.sync();
      expect(second.pushed, 101);
      expect(batches.map((batch) => batch.length), [1, 100, 1]);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(jsonEncode(batches.first), isNot(contains('waiting')));
    },
  );
}
