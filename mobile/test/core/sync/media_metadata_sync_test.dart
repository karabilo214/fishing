import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/media_metadata_sync_handler.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockMedia extends Mock implements MediaRepository;

void main() {
  for (final scenario in [
    'stored',
    'session_changed',
    'unavailable',
    'ending',
  ]) {
    test(
      'media pull $scenario keeps cursor consistent with durable metadata',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
        addTearDown(() async {
          dio.close(force: true);
          await db.close();
        });
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': 'owner'}),
              ),
            );
        if (scenario == 'ending') {
          await db
              .into(db.syncState)
              .insert(
                SyncStateCompanion.insert(key: 'session_ending', value: 'true'),
              );
        }
        var context = const MediaOwnerContext(
          ownerId: 'owner',
          cloudAllowed: true,
          sessionEpoch: 1,
        );
        var applied = 0;
        var requests = 0;
        final media = MockMedia();
        when(() => media.context).thenReturn(() => context);
        when(() => media.applyRemoteMetadata('owner', 'photo', '7', null))
            .thenAnswer((_) async {
              applied++;
              if (scenario == 'session_changed') {
                context = const MediaOwnerContext(
                  ownerId: null,
                  cloudAllowed: false,
                  sessionEpoch: 2,
                );
              }
            });
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests++;
              handler.resolve(
                Response<Map<String, Object?>>(
                  requestOptions: request,
                  data: {
                    'data': {
                      'cursor': 'accepted',
                      'has_more': false,
                      'changes': [
                        {
                          'entity': 'media',
                          'id': 'photo',
                          'version': 7,
                          'deleted': true,
                          'data': null,
                        },
                      ],
                    },
                  },
                ),
              );
            },
          ),
        );
        final report = await SyncEngine(
          db: db,
          api: SyncApi(ApiClient(dio)),
          queue: SyncQueue(db),
          guardSession: true,
          handlers: [
            MediaMetadataSyncHandler(
              db,
              scenario == 'unavailable' ? null : media,
            ),
          ],
        ).sync();
        final cursor = await (db.select(
          db.syncState,
        )..where((r) => r.key.equals(SyncEngine.cursorKey))).getSingleOrNull();
        expect(cursor?.value, scenario == 'stored' ? 'accepted' : null);
        expect(
          applied,
          ['stored', 'session_changed'].contains(scenario) ? 1 : 0,
        );
        expect(requests, scenario == 'ending' ? 0 : 1);
        expect(
          report.offline,
          ['session_changed', 'unavailable'].contains(scenario),
        );
      },
    );
  }
}
