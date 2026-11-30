import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_engine_factory.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/profile/data/profile_sync_handler.dart';
import 'package:flutter_test/flutter_test.dart';

import '../network/fake_adapter.dart';

const userId = '11111111-1111-1111-1111-111111111111';

Map<String, Object?> profileRecord({String? nickname, String country = 'DE'}) =>
    {
      'public_id': 'K7Q2MZ',
      'nickname': nickname,
      'country_code': country,
      'experience': null,
      'fishing_from': null,
      'fishing_methods': <String>[],
    };

Map<String, Object?> change(
  String entity,
  int version,
  Map<String, Object?> data,
) => {
  'entity': entity,
  'id': userId,
  'version': version,
  'deleted': false,
  'data': data,
};

void main() {
  late AppDatabase db;
  late FakeAdapter adapter;
  late DateTime now;
  late SyncQueue queue;
  late SyncEngine engine;
  late List<Map<String, Object?>> pushedBodies;
  late List<Map<String, Object?>> Function(List<Map<String, Object?>> ops)
  pushResponder;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    adapter = FakeAdapter();
    now = DateTime.utc(2026, 12);
    queue = SyncQueue(db, clock: () => now);
    pushedBodies = [];
    pushResponder = (ops) => [
      for (final op in ops)
        {
          'op_id': op['op_id'],
          'status': 'applied',
          'version': (op['base_version'] as int? ?? 0) + 1,
          'record': {
            ...profileRecord(),
            ...(op['data']! as Map<String, Object?>),
          },
        },
    ];

    adapter
      ..on('POST', '/sync/push', (o) {
        final body = o.data as Map<String, Object?>;
        pushedBodies.add(body);
        final ops = (body['operations']! as List<Object?>)
            .cast<Map<String, Object?>>();
        return json(200, {
          'data': {'results': pushResponder(ops)},
        });
      })
      ..on(
        'GET',
        '/sync/pull',
        (o) => json(200, {
          'data': {
            'changes': <Object?>[],
            'cursor': o.queryParameters['cursor'],
            'has_more': false,
          },
        }),
      );

    final client = buildApiClient(
      environment: const AppEnvironment(
        env: AppEnv.dev,
        apiBaseUrl: 'http://test/api/v1',
      ),
      store: MemoryTokenStore(),
      onSessionExpired: () async {},
      adapter: adapter,
    );
    engine = SyncEngine(
      db: db,
      api: SyncApi(client),
      queue: queue,
      handlers: [ProfileSyncHandler(db), PreferencesSyncHandler(db)],
      hasBaseline: () => hasAccountBaseline(db),
    );
  });

  tearDown(() => db.close());

  Future<List<OutboxData>> outbox() => db.select(db.outbox).get();

  test('a copy missing the account records pulls again from zero', () async {
    // Found on a phone: cursor 12, no local profile, nothing ever came back.
    await db.batch(
      (b) => b.insertAll(db.syncState, [
        SyncStateCompanion.insert(
          key: 'account',
          value: jsonEncode({'id': userId}),
        ),
        SyncStateCompanion.insert(key: SyncEngine.cursorKey, value: '12'),
      ]),
    );
    final cursors = <Object?>[];
    adapter.on('GET', '/sync/pull', (o) {
      cursors.add(o.queryParameters['cursor']);
      return json(200, {
        'data': {
          'changes': o.queryParameters['cursor'] == '0'
              ? [
                  change('profile', 1, profileRecord(nickname: 'Pike')),
                  change('preferences', 1, {
                    'units': {
                      'length': 'm',
                      'distance': 'km',
                      'weight': 'kg',
                      'temperature': 'c',
                      'speed': 'm_s',
                      'pressure': 'hpa',
                    },
                  }),
                ]
              : <Object?>[],
          'cursor': '12',
          'has_more': false,
        },
      });
    });

    await engine.sync();
    expect(cursors, ['0']);
    expect((await db.select(db.profiles).getSingle()).nickname, 'Pike');

    // Complete now: the next run continues from the cursor.
    await engine.sync();
    expect(cursors, ['0', '12']);
  });

  test('first sync pulls the server state and stores the cursor', () async {
    adapter.on(
      'GET',
      '/sync/pull',
      (o) => json(200, {
        'data': {
          'changes': [
            change('profile', 1, profileRecord(nickname: 'Pike')),
            change('preferences', 1, {
              'units': {
                'length': 'm',
                'distance': 'km',
                'weight': 'kg',
                'temperature': 'c',
                'speed': 'm_s',
                'pressure': 'hpa',
              },
            }),
          ],
          'cursor': '42',
          'has_more': false,
        },
      }),
    );

    final report = await engine.sync();

    expect(report.pulled, 2);
    final profile = await db.select(db.profiles).getSingle();
    expect(profile.nickname, 'Pike');
    expect(profile.version, 1);
    expect((await db.select(db.preferences).getSingle()).lengthUnit, 'm');
    expect((await db.select(db.syncState).getSingle()).value, '42');
  });

  test('pages through pull until has_more is false', () async {
    adapter.on('GET', '/sync/pull', (o) {
      final first = o.queryParameters['cursor'] == '0';
      return json(200, {
        'data': {
          'changes': [
            change(
              'profile',
              first ? 1 : 2,
              profileRecord(nickname: first ? 'A' : 'B'),
            ),
          ],
          'cursor': first ? '10' : '20',
          'has_more': first,
        },
      });
    });

    await engine.sync();

    expect((await db.select(db.profiles).getSingle()).nickname, 'B');
    expect((await db.select(db.syncState).getSingle()).value, '20');
  });

  test('pushes a queued change and stores the new server version', () async {
    await queue.enqueueUpsert(
      entity: 'profile',
      recordId: userId,
      baseVersion: 1,
      data: {'nickname': 'Щука'},
    );

    final report = await engine.sync();

    expect(report.pushed, 1);
    expect(await outbox(), isEmpty);
    final profile = await db.select(db.profiles).getSingle();
    expect(profile.nickname, 'Щука');
    expect(profile.version, 2);
  });

  test('merges several edits of a record into one operation', () async {
    await queue.enqueueUpsert(
      entity: 'profile',
      recordId: userId,
      baseVersion: 1,
      data: {'nickname': 'A'},
    );
    await queue.enqueueUpsert(
      entity: 'profile',
      recordId: userId,
      baseVersion: 1,
      data: {'country_code': 'NO'},
    );

    final pending = await outbox();
    expect(pending, hasLength(1));
    expect(jsonDecode(pending.single.data), {
      'nickname': 'A',
      'country_code': 'NO',
    });
  });

  test('merges nested objects of pending edits key by key', () async {
    await queue.enqueueUpsert(
      entity: 'preferences',
      recordId: userId,
      baseVersion: 1,
      data: {
        'units': {'length': 'ft'},
      },
    );
    await queue.enqueueUpsert(
      entity: 'preferences',
      recordId: userId,
      baseVersion: 1,
      data: {
        'units': {'pressure': 'mmhg'},
      },
    );

    expect(jsonDecode((await outbox()).single.data), {
      'units': {'length': 'ft', 'pressure': 'mmhg'},
    });
  });

  test('on conflict keeps the server state, re-applies local fields '
      'and re-sends them (AC-024)', () async {
    await queue.enqueueUpsert(
      entity: 'profile',
      recordId: userId,
      baseVersion: 1,
      data: {'nickname': 'From phone'},
    );
    var call = 0;
    pushResponder = (ops) {
      call++;
      final op = ops.single;
      if (call == 1) {
        return [
          {
            'op_id': op['op_id'],
            'status': 'conflict',
            'code': 'sync_conflict',
            'version': 3,
            'record': profileRecord(nickname: 'From tablet', country: 'SE'),
          },
        ];
      }
      return [
        {
          'op_id': op['op_id'],
          'status': 'applied',
          'version': 4,
          'record': {
            ...profileRecord(country: 'SE'),
            ...(op['data']! as Map<String, Object?>),
          },
        },
      ];
    };

    final report = await engine.sync();

    expect(report.conflicts, 1);
    // Re-sent on top of the server version with the local change only.
    final resent =
        (pushedBodies.last['operations']! as List<Object?>).single!
            as Map<String, Object?>;
    expect(resent['base_version'], 3);
    expect(resent['data'], {'nickname': 'From phone'});

    final profile = await db.select(db.profiles).getSingle();
    expect(profile.nickname, 'From phone'); // the user's edit is not lost
    expect(profile.countryCode, 'SE'); // the other device's edit is not lost
    expect(profile.version, 4);
    expect(await outbox(), isEmpty);
  });

  test(
    'without network keeps changes and retries later with backoff',
    () async {
      adapter.routes.remove('POST /sync/push');
      await queue.enqueueUpsert(
        entity: 'profile',
        recordId: userId,
        baseVersion: 1,
        data: {'nickname': 'A'},
      );

      final report = await engine.sync();

      expect(report.offline, isTrue);
      final entry = (await outbox()).single;
      expect(entry.status, OutboxStatus.retry);
      expect(entry.attempts, 1);
      expect(entry.nextAttemptAt, now.add(const Duration(seconds: 5)));

      expect(await queue.due(), isEmpty);
      now = now.add(const Duration(seconds: 6));
      expect(await queue.due(), hasLength(1));
    },
  );

  test('a rejected change is marked failed and not re-sent', () async {
    await queue.enqueueUpsert(
      entity: 'profile',
      recordId: userId,
      baseVersion: 1,
      data: {'nickname': '<bad>'},
    );
    pushResponder = (ops) => [
      {
        'op_id': ops.single['op_id'],
        'status': 'rejected',
        'code': 'validation_failed',
      },
    ];

    final report = await engine.sync();

    expect(report.failed, 1);
    final entry = (await outbox()).single;
    expect(entry.status, OutboxStatus.failed);
    expect(entry.lastError, 'validation_failed');
    expect(await queue.due(), isEmpty);
  });

  test('does not overwrite a record that has unsent local changes', () async {
    await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            userId: userId,
            publicId: 'K7Q2MZ',
            nickname: const Value('Local'),
            version: 1,
          ),
        );
    adapter
      ..routes.remove('POST /sync/push')
      ..on(
        'GET',
        '/sync/pull',
        (o) => json(200, {
          'data': {
            'changes': [
              change('profile', 2, profileRecord(nickname: 'Server')),
            ],
            'cursor': '5',
            'has_more': false,
          },
        }),
      );
    await queue.enqueueUpsert(
      entity: 'profile',
      recordId: userId,
      baseVersion: 1,
      data: {'nickname': 'Local'},
    );
    await queue.scheduleRetry(await outbox(), 'offline');
    now = now.subtract(const Duration(minutes: 1)); // retry not due yet

    // Push is skipped (not due), pull runs.
    await engine.sync();

    expect((await db.select(db.profiles).getSingle()).nickname, 'Local');
  });

  test('re-sends operations interrupted by a crash', () async {
    await queue.enqueueUpsert(
      entity: 'profile',
      recordId: userId,
      baseVersion: 1,
      data: {'nickname': 'A'},
    );
    await queue.markProcessing(await outbox());

    await engine.sync();

    expect(await outbox(), isEmpty);
    expect(pushedBodies, hasLength(1));
  });

  test('concurrent sync calls share one run', () async {
    await queue.enqueueUpsert(
      entity: 'profile',
      recordId: userId,
      baseVersion: 1,
      data: {'nickname': 'A'},
    );

    await Future.wait([engine.sync(), engine.sync(), engine.sync()]);

    expect(pushedBodies, hasLength(1));
  });
}
