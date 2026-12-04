// Mock response callbacks are separate protocol phases.
// ignore_for_file: cascade_invocations
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_handler.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_resolution.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends Fake implements ApiClient {
  Future<Map<String, dynamic>> Function(String, Object?)? send;
  Future<Map<String, dynamic>> Function(String)? fetch;
  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, Object?>? query,
    String? accountId,
  }) async => await fetch?.call(path) ?? {'data': null};
  @override
  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    String? idempotencyKey,
    String? accountId,
  }) async => await send?.call(path, data) ?? {'data': null};
}

class _SignIn extends SessionController {
  @override
  SessionState build() => const SignedOut();
}

class _GuardHandler extends Fake
    implements SyncEntityHandler, SyncPreparation, SyncRejectionObserver {
  new(this.db, this.phase, this.invalidate);
  final AppDatabase db;
  final String phase;
  final void Function() invalidate;
  @override
  String get entity => 'guard';
  Future<void> write() async {
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'private_handler_write',
            value: 'must rollback',
          ),
        );
    await Future<void>.delayed(Duration.zero);
    invalidate();
  }

  @override
  Future<void> onRejected(OutboxData operation, String code) => write();

  @override
  Future<void> preparePush() async {
    if (phase == 'prepare') await write();
  }

  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => write();
  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {
    await write();
    return {'value': 2};
  }
}

class _CompletionGuard extends FishingSyncHandler {
  const new(super.db, super.entity, this.invalidate);
  final void Function() invalidate;
  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {
    final result = await super.onConflict(op, version, record);
    invalidate();
    return result;
  }
}

void main() => fishingSyncResolutionTests();

void fishingSyncResolutionTests({
  Map<String, Object?> Function()? fixtureLoader,
}) {
  late AppDatabase db;
  late Map<String, Object?> fixture;
  late String owner;
  late String id;
  late _Api api;
  const otherId = '20000000-0000-4000-8000-000000000002';
  Map<String, Object?> value(String key) =>
      fishingObject(jsonDecode(jsonEncode(fixture[key])));
  Map<String, Object?> cloud() {
    final data = value('session');
    fishingObject(data['session'])['id'] = otherId;
    return {'id': otherId, 'version': 8, ...data};
  }

  setUp(() async {
    fixture =
        fixtureLoader?.call() ??
        fishingObject(
          jsonDecode(
            File('../backend/tests/Fixtures/fishing-sync-v1.json')
                .readAsStringSync(),
          ),
        );
    owner = fixture['owner_id']! as String;
    id = fixture['session_id']! as String;
    db = AppDatabase(NativeDatabase.memory());
    api = _Api();
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner}),
          ),
        );
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'session_generation',
            value: 'synthetic-generation',
          ),
        );
    await installFishingWire(
      db,
      owner,
      fishingSessionEntity,
      id,
      value('session'),
    );
    await FishingSyncStore(db).session(owner, id);
  });
  tearDown(() => db.close());

  test('fresh sign-in pauses for an explicit cloud active choice', () async {
    api.fetch = (_) async => {'data': cloud()};
    final account = Account(
      id: owner,
      email: 'fixture@example.test',
      emailVerified: true,
      hasPassword: true,
      locale: 'en',
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(MemoryTokenStore()),
        sessionControllerProvider.overrideWith(_SignIn.new),
        guestDataHandlersProvider.overrideWithValue([]),
        fishingCloudReconciliationEnabledProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(sessionControllerProvider.notifier)
        .signedIn(
          AuthResult(
            account: account,
            tokens: SessionTokens(
              accessToken: 'synthetic-access',
              refreshToken: 'synthetic-refresh',
              accessTokenExpiresAt: DateTime.utc(2030),
              refreshTokenExpiresAt: DateTime.utc(2031),
              deviceId: 'synthetic-device',
            ),
          ),
        );
    expect(
      container.read(sessionControllerProvider),
      isA<ConfirmFishingSession>(),
    );
    expect(
      redirectFor(container.read(sessionControllerProvider), AppRoutes.home),
      AppRoutes.fishingConflicts,
    );
    expect((await db.select(db.fishingSessions).get()).single.id, id);
  });

  test('late active lookup cannot modify another login generation', () async {
    final response = Completer<Map<String, dynamic>>();
    api.fetch = (_) => response.future;
    final service = FishingSyncResolution(db, api, isCurrent: () => true);
    final pending = service.reconcileActive(owner);
    await Future<void>.delayed(Duration.zero);
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'session_generation',
            value: 'new-generation',
          ),
        );
    response.complete({'data': cloud()});
    await expectLater(pending, throwsA(isA<FishingResolutionCancelled>()));
    expect(
      (await db.select(db.fishingSyncRecords).get()).single.conflict,
      isNull,
    );
  });

  for (final keepCloud in [false, true]) {
    test(
      'active choice preserves both histories and keeps cloud=$keepCloud',
      () async {
        api.fetch = (_) async => {'data': cloud()};
        final service = FishingSyncResolution(db, api, isCurrent: () => true);
        expect(await service.reconcileActive(owner), isTrue);
        final row = (await db.select(db.fishingSyncRecords).get()).single;
        api.send = (path, raw) async {
          expect(path, '/sessions/resolve-active');
          final request = fishingObject(raw);
          final records = <Map<String, Object?>>[];
          for (final entry in request['sessions']! as List<Object?>) {
            final item = fishingObject(entry);
            final data = fishingObject(item['data']);
            if (item['id'] != request['selected_id']) {
              fishingObject(data['session'])['ended_at'] = request['ended_at'];
            }
            records.add({'id': item['id'], 'version': 9, ...data});
          }
          return {
            'data': {'records': records},
          };
        };
        await service.chooseActive(row, keepCloud ? otherId : id);
        final sessions = await db.select(db.fishingSessions).get();
        expect(sessions, hasLength(2));
        expect(
          sessions.where((row) => row.status == 'active').single.id,
          keepCloud ? otherId : id,
        );
        expect(
          (await db.select(db.fishingSyncRecords).get()).every(
            (row) => row.conflict == null && !row.dirty,
          ),
          isTrue,
        );
      },
    );
  }

  test(
    'a lost resolution response keeps an identical endedAt for retry',
    () async {
      api.fetch = (_) async => {'data': cloud()};
      final service = FishingSyncResolution(db, api, isCurrent: () => true);
      await service.reconcileActive(owner);
      final requests = <Map<String, Object?>>[];
      api.send = (_, raw) async {
        requests.add(fishingObject(raw));
        throw StateError('lost response');
      };
      var row = (await db.select(db.fishingSyncRecords).get()).single;
      await expectLater(service.chooseActive(row, id), throwsStateError);
      row = (await db.select(db.fishingSyncRecords).get()).single;
      await expectLater(service.chooseActive(row, id), throwsStateError);
      expect(requests[0], requests[1]);
      expect(
        (await db.select(db.fishingSessions).get()).single.status,
        'active',
      );
    },
  );

  test(
    'explicit keep-edit after remote deletion restores using tombstone CAS',
    () async {
      final eventId = fixture['event_id']! as String;
      final eventHandler = FishingSyncHandler(db, fishingEventEntity);
      final sessionRow = (await db.select(db.fishingSyncRecords).get()).single;
      // Simulate the parent's earlier successful acknowledgement.
      await db.customStatement(
        'UPDATE fishing_sync_records SET dirty = 0, server_version = 1 '
        'WHERE record_id = ?',
        [sessionRow.recordId],
      );
      await eventHandler.applyRemote(
        SyncChange(
          entity: fishingEventEntity,
          id: eventId,
          version: 1,
          deleted: false,
          data: value('event'),
        ),
      );
      final local = value('event');
      fishingObject(fishingObject(local['catch_details'])['input'])['notes'] =
          'keep this edit';
      await installFishingWire(db, owner, fishingEventEntity, eventId, local);
      await FishingSyncStore(db).event(owner, eventId);
      await eventHandler.preparePush();
      final old = (await db.select(db.outbox).get()).single;
      final tombstone = value('event');
      fishingObject(tombstone['event'])['deleted'] = true;
      fishingObject(tombstone['catch_details'])['deleted'] = true;
      await eventHandler.onConflict(old, 2, tombstone);
      await db.customStatement('DELETE FROM outbox');
      final conflict = await FishingSyncStore(db)
          .read(owner, fishingEventEntity, eventId);
      await FishingSyncResolution(
        db,
        api,
        isCurrent: () => true,
      ).chooseFields(conflict!, {'deleted': true});
      api.send = (_, raw) async {
        final op = fishingObject(
          (fishingObject(raw)['operations']! as List<Object?>).single,
        );
        expect(op['base_version'], 2);
        expect(
          fishingObject(fishingObject(op['data'])['event'])['deleted'],
          isFalse,
        );
        return {
          'data': {
            'results': [
              {
                'op_id': op['op_id'],
                'status': 'applied',
                'version': 3,
                'record': op['data'],
              },
            ],
          },
        };
      };
      api.fetch = (_) async => {
        'data': {'changes': <Object?>[], 'cursor': '12', 'has_more': false},
      };
      final report = await SyncEngine(
        db: db,
        api: SyncApi(api),
        queue: SyncQueue(db),
        handlers: [eventHandler],
        guardSession: true,
      ).sync();
      expect(report.pushed, 1);
      expect(report.conflicts, 0);
      final done = await FishingSyncStore(db)
          .read(owner, fishingEventEntity, eventId);
      expect(done!.serverVersion, 3);
      expect(done.dirty, isFalse);
      expect((await db.select(db.fishingEvents).get()).single.deleted, isFalse);
    },
  );
  test('engine delivers canonical pull despite a pending '
      'session operation', () async {
    final local = value('session');
    fishingObject(local['session'])['ended_at'] = '2026-12-03T11:00:00.000Z';
    final remote = value('session');
    fishingObject(remote['session'])['ended_at'] = '2026-12-03T12:00:00.000Z';
    await installFishingWire(db, owner, fishingSessionEntity, id, local);
    final store = FishingSyncStore(db);
    await store.session(owner, id);
    // Missing push result schedules a retry; the canonical pull must still run.
    api.send = (_, _) async => {
      'data': {'results': <Object?>[]},
    };
    api.fetch = (_) async => {
      'data': {
        'changes': [
          {
            'entity': fishingSessionEntity,
            'id': id,
            'version': 2,
            'deleted': false,
            'data': remote,
          },
        ],
        'cursor': '10',
        'has_more': false,
      },
    };
    final report = await SyncEngine(
      db: db,
      api: SyncApi(api),
      queue: SyncQueue(db),
      handlers: [FishingSyncHandler(db, fishingSessionEntity)],
      guardSession: true,
    ).sync();
    expect(report.pulled, 1);
    final row = (await store.read(owner, fishingSessionEntity, id))!;
    expect(row.dirty, isFalse);
    expect(row.serverVersion, 2);
    expect(await db.select(db.outbox).get(), isEmpty);
  });

  test('API rejection code survives clearing transient outbox', () async {
    await installFishingWire(
      db,
      owner,
      fishingSessionEntity,
      id,
      value('session'),
    );
    final store = FishingSyncStore(db);
    await store.session(owner, id);
    api.send = (_, raw) async {
      final op = fishingObject(
        (fishingObject(raw)['operations']! as List).single,
      );
      return {
        'data': {
          'results': [
            {
              'op_id': op['op_id'],
              'status': 'rejected',
              'code': 'session_immutable',
            },
          ],
        },
      };
    };
    api.fetch = (_) async => {
      'data': {'changes': <Object?>[], 'cursor': '10', 'has_more': false},
    };
    final report = await SyncEngine(
      db: db,
      api: SyncApi(api),
      queue: SyncQueue(db),
      handlers: [FishingSyncHandler(db, fishingSessionEntity)],
      guardSession: true,
    ).sync();
    expect(report.failed, 1);
    await db.clearAll();
    final row = (await store.read(owner, fishingSessionEntity, id))!;
    expect(
      (jsonDecode(row.failureHistory) as List<Object?>)
          .map(fishingObject)
          .single['code'],
      'session_immutable',
    );
    expect(
      (jsonDecode(row.failureHistory) as List<Object?>)
          .map(fishingObject)
          .single['data'],
      isNotNull,
    );
    expect(await db.select(db.fishingSessions).get(), hasLength(1));
  });

  test(
    'epoch change after canonical completion rolls back archive time and queue',
    () async {
      final local = value('session');
      fishingObject(local['session'])['ended_at'] = '2026-12-03T11:00:00.000Z';
      final remote = value('session');
      fishingObject(remote['session'])['ended_at'] = '2026-12-03T12:00:00.000Z';
      await installFishingWire(db, owner, fishingSessionEntity, id, local);
      final store = FishingSyncStore(db);
      await store.session(owner, id);
      var current = true;
      api.send = (_, raw) async {
        final op = fishingObject(
          (fishingObject(raw)['operations']! as List).single,
        );
        return {
          'data': {
            'results': [
              {
                'op_id': op['op_id'],
                'status': 'conflict',
                'version': 2,
                'record': remote,
              },
            ],
          },
        };
      };
      final report = await SyncEngine(
        db: db,
        api: SyncApi(api),
        queue: SyncQueue(db),
        handlers: [
          _CompletionGuard(db, fishingSessionEntity, () => current = false),
        ],
        guardSession: true,
        sessionIsCurrent: () => current,
      ).sync();
      expect(report.pushed, 0);
      final row = (await store.read(owner, fishingSessionEntity, id))!;
      expect(row.failureHistory, '[]');
      expect(row.dirty, isTrue);
      expect(row.serverVersion, isNull);
      expect(
        (await db.select(db.fishingSessions).get()).single.endedAt,
        DateTime.utc(2026, 12, 3, 11),
      );
      expect(await db.select(db.outbox).get(), hasLength(1));
    },
  );

  for (final phase in ['prepare', 'applied', 'conflict', 'rejected']) {
    test(
      'session change during $phase rolls back journal and outbox mutation',
      () async {
        var current = true;
        final queue = SyncQueue(db);
        await queue.enqueueUpsert(
          entity: 'guard',
          recordId: id,
          baseVersion: null,
          data: {'value': 1},
        );
        api.send = (_, raw) async {
          final op = fishingObject(
            (fishingObject(raw)['operations']! as List<Object?>).single,
          );
          return {
            'data': {
              'results': [
                {
                  'op_id': op['op_id'],
                  'status': phase,
                  'version': 1,
                  'record': <String, Object?>{},
                },
              ],
            },
          };
        };
        final engine = SyncEngine(
          db: db,
          api: SyncApi(api),
          queue: queue,
          guardSession: true,
          sessionIsCurrent: () => current,
          handlers: [_GuardHandler(db, phase, () => current = false)],
        );
        final report = await engine.sync();
        expect(report.pushed, 0);
        expect(
          (await db.select(db.syncState).get()).any(
            (r) => r.key == 'private_handler_write',
          ),
          isFalse,
        );
        expect(await db.select(db.outbox).get(), hasLength(1));
      },
    );
  }

  test('guest choice closes existing account journal '
      'while preserving its server CAS', () async {
    final store = FishingSyncStore(db);
    final baseline = value('session');
    await db.customStatement(
      'UPDATE fishing_sync_records SET dirty = 0, '
      'server_version = 11, baseline = ?',
      [jsonEncode(baseline)],
    );
    final guest = value('session');
    fishingObject(guest['session'])
      ..['id'] = otherId
      ..['owner_id'] = 'guest';
    await installFishingWire(db, 'guest', fishingSessionEntity, otherId, guest);
    await store.session('guest', otherId);
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    final end = DateTime.utc(2026, 12, 3, 12);
    await FishingSessionsGuestData(
      db,
      clock: () => end,
    ).transferTo(owner, keepActiveSessionId: otherId);
    final accountJournal = await store.read(owner, fishingSessionEntity, id);
    final adopted = await store.read(owner, fishingSessionEntity, otherId);
    expect(accountJournal!.serverVersion, 11);
    expect(accountJournal.baseline, jsonEncode(baseline));
    expect(
      fishingObject(
        fishingObject(jsonDecode(accountJournal.payload))['session'],
      )['ended_at'],
      end.toIso8601String(),
    );
    expect(accountJournal.dirty, isTrue);
    expect(adopted!.serverVersion, isNull);
    expect(
      (await db.select(db.fishingSessions).get())
          .singleWhere((row) => row.status == 'active')
          .id,
      otherId,
    );
  });

  test(
    'known deleted ready photo can no longer block corrected text sync',
    () async {
      const photoId = '50000000-0000-4000-8000-000000000001';
      final eventId = fixture['event_id']! as String;
      await db.customStatement(
        'UPDATE fishing_sync_records SET dirty = 0, server_version = 1',
      );
      final event = value('event');
      fishingObject(
        fishingObject(event['catch_details'])['input'],
      )['photo_ids'] = [
        photoId,
      ];
      fishingObject(fishingObject(event['catch_details'])['input'])['notes'] =
          'manual history survives missing photo';
      event['photo_ids'] = [photoId];
      await installFishingWire(db, owner, fishingEventEntity, eventId, event);
      await FishingSyncStore(db)
          .record(owner, fishingEventEntity, eventId, event);
      var remoteDeleted = false;
      final handler = FishingSyncHandler(
        db,
        fishingEventEntity,
        readyPhotos: (_, ids) async => remoteDeleted ? {} : ids,
        unavailablePhotos: (_, ids) async => remoteDeleted ? ids : {},
      );
      var requests = 0;
      final opIds = <String>[];
      api.send = (_, raw) async {
        requests++;
        final op = fishingObject(
          (fishingObject(raw)['operations']! as List<Object?>).single,
        );
        opIds.add(op['op_id']! as String);
        if (!remoteDeleted) {
          return {
            'data': {
              'results': [
                {
                  'op_id': op['op_id'],
                  'status': 'rejected',
                  'code': 'validation_failed',
                },
              ],
            },
          };
        }
        final data = fishingObject(op['data']);
        expect(data['photo_ids'], isEmpty);
        expect(
          fishingObject(
            fishingObject(data['catch_details'])['input'],
          )['photo_ids'],
          [photoId],
        );
        return {
          'data': {
            'results': [
              {
                'op_id': op['op_id'],
                'status': 'applied',
                'version': 2,
                'record': data,
              },
            ],
          },
        };
      };
      api.fetch = (_) async {
        // The media metadata pull establishes that the remote copy is deleted.
        remoteDeleted = true;
        return {
          'data': {'changes': <Object?>[], 'cursor': '17', 'has_more': false},
        };
      };
      final engine = SyncEngine(
        db: db,
        api: SyncApi(api),
        queue: SyncQueue(db),
        handlers: [handler],
        guardSession: true,
      );
      expect((await engine.sync()).failed, 1);
      expect((await engine.sync()).pushed, 1);
      expect(requests, 2);
      expect(opIds.toSet(), hasLength(2));
      final journal = await FishingSyncStore(db)
          .read(owner, fishingEventEntity, eventId);
      expect(jsonDecode(journal!.failureHistory), hasLength(1));
      expect(
        journal.payload,
        contains('manual history survives missing photo'),
      );
      expect(journal.dirty, isFalse);
    },
  );

  test(
    'point-change dependency is pushed before a catch with an earlier UUID',
    () async {
      final eventId = fixture['event_id']! as String;
      const pointId = '30000000-0000-4000-8000-000000000003';
      await db.customStatement(
        'UPDATE fishing_sync_records SET dirty = 0, server_version = 1',
      );
      final point = value('event')..['catch_details'] = null;
      final pointEvent = fishingObject(point['event']);
      pointEvent
        ..['id'] = pointId
        ..['type'] = 'point_change'
        ..['location_event_id'] = pointId
        ..['occurred_at'] = '2026-12-03T10:04:00.000Z'
        ..['recorded_at'] = '2026-12-03T10:04:00.000Z';
      pointEvent['point_snapshot'] = {
        ...fishingObject(
          fishingObject(value('session')['session'])['initial_snapshot'],
        ),
        'captured_at': '2026-12-03T10:04:00.000Z',
      };
      final catchData = value('event');
      fishingObject(catchData['event'])['location_event_id'] = pointId;
      await installFishingWire(db, owner, fishingEventEntity, pointId, point);
      await installFishingWire(
        db,
        owner,
        fishingEventEntity,
        eventId,
        catchData,
      );
      final sent = <String>[];
      api.send = (_, raw) async {
        final operations = (fishingObject(raw)['operations']! as List<Object?>)
            .map(fishingObject)
            .toList();
        expect(operations, hasLength(1));
        sent.add(operations.single['id']! as String);
        return {
          'data': {
            'results': [
              for (final op in operations)
                {
                  'op_id': op['op_id'],
                  'status': 'applied',
                  'version': 1,
                  'record': op['data'],
                },
            ],
          },
        };
      };
      api.fetch = (_) async => {
        'data': {'changes': <Object?>[], 'cursor': '22', 'has_more': false},
      };
      final report = await SyncEngine(
        db: db,
        api: SyncApi(api),
        queue: SyncQueue(db),
        handlers: [FishingSyncHandler(db, fishingEventEntity)],
        guardSession: true,
      ).sync();
      expect(report.pushed, 2);
      expect(sent, [pointId, eventId]);
    },
  );

  for (final newActive in [false, true]) {
    test('stale active choice refreshes after cloud completion; '
        'third active=$newActive', () async {
      final service = FishingSyncResolution(db, api, isCurrent: () => true);
      api.fetch = (_) async => {'data': cloud()};
      await service.reconcileActive(owner);
      final row = (await db.select(db.fishingSyncRecords).get()).single;
      final oldCloud = cloud();
      fishingObject(oldCloud['session'])['ended_at'] =
          '2026-12-03T11:00:00.000Z';
      oldCloud['version'] = 9;
      final third = cloud();
      const thirdId = '20000000-0000-4000-8000-000000000003';
      third['id'] = thirdId;
      fishingObject(third['session'])['id'] = thirdId;
      api.fetch = (path) async => {
        'data': path == '/sessions/active'
            ? (newActive ? third : null)
            : oldCloud,
      };
      api.send = (_, _) async => throw const ApiFailure(
        status: 409,
        code: 'session_active_conflict',
        title: 'Changed',
      );
      await expectLater(
        service.chooseActive(row, id),
        throwsA(isA<FishingActiveSelectionChanged>()),
      );
      final fresh = await FishingSyncStore(db)
          .read(owner, fishingSessionEntity, id);
      if (newActive) {
        expect(
          fishingObject(
            fishingObject(jsonDecode(fresh!.conflict!))['active'],
          )['id'],
          thirdId,
        );
      } else {
        expect(fresh!.conflict, isNull);
      }
      expect(jsonDecode(fresh.failureHistory), hasLength(1));
      final histories = await db.select(db.fishingSessions).get();
      expect(
        histories.singleWhere((row) => row.id == otherId).status,
        'completed',
      );
      expect(histories.singleWhere((row) => row.id == id).status, 'active');
    });
  }
}
