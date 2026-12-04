import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/no_bite/data/no_bite_repository.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = '10000000-0000-4000-8000-000000000001';
const operation = '20000000-0000-4000-8000-000000000001';
String eventId(int n) =>
    '30000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
void main() {
  late AppDatabase db;
  late FishingSessionRepository sessions;
  late NoBiteRepository repo;
  late MediaOwnerContext access;
  late DateTime now;
  late String session;
  late Dio dio;
  late List<String> keys;
  late List<Object?> bodies;
  late int gets;
  late bool uncertain;
  late bool invalid;
  late Completer<void>? delay;
  Map<String, Object?> result() => {
    'session_id': session,
    'language': 'en',
    'context_digest': 'b' * 64,
    'source_revision': 'a' * 64,
    'quota_units': 1,
    'task_version': 'test/v1',
    'checked_at': '2026-12-04T12:00:00Z',
    'warnings': <String>[],
    'regulations': 'unknown',
    'cache_valid_until': null,
    'recommendation': {
      'schema_version': 'ai-output/v2',
      'task_type': 'NO_BITE_ANALYSIS',
      'status': 'partial',
      'data_quality': 'partial',
      'recommendations': [
        {
          'id': 'advice',
          'title': 'Try another tactic',
          'reason': 'Synthetic alternative.',
          'confidence': null,
          'warnings': <String>[],
          'source_ids': <String>[],
          'tackle_ids': <String>[],
          'zone_ids': <String>[],
          'fact_claim_ids': <String>[],
        },
      ],
      'missing_data': ['regulations'],
      'valid_until': null,
      'fact_claims': <Object?>[],
    },
  };
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 4, 10);
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 1,
    );
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner, 'email_verified': true}),
          ),
        );
    sessions = FishingSessionRepository(
      db,
      isOwner: (id) => access.ownerId == id,
      epoch: () => access.sessionEpoch,
      clock: () => now,
    );
    session = (await sessions.startOrResume(
      owner,
      FishingStartInput(placeName: 'Synthetic private place'),
    ))!.session.id;
    await (db.update(
      db.fishingSyncRecords,
    )..where((r) => r.ownerId.equals(owner))).write(
      const FishingSyncRecordsCompanion(
        dirty: Value(false),
        serverVersion: Value(1),
      ),
    );
    keys = [];
    bodies = [];
    gets = 0;
    uncertain = false;
    invalid = false;
    delay = null;
    dio = Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final post = options.method == 'POST';
          if (post) {
            keys.add(options.headers['Idempotency-Key']! as String);
            bodies.add(jsonDecode(jsonEncode(options.data)));
            if (uncertain) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.connectionError,
                ),
              );
              return;
            }
          } else {
            gets++;
          }
          if (delay != null) await delay!.future;
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: post ? 202 : 200,
              data: {
                'data': {
                  'id': invalid ? eventId(99) : operation,
                  'type': 'ai.no_bite_analysis',
                  'status': post ? 'pending' : 'succeeded',
                  'result': post ? null : result(),
                  'error': null,
                },
              },
            ),
          );
        },
      ),
    );
    repo = NoBiteRepository(db, ApiClient(dio), context: () => access);
  });
  tearDown(() async {
    repo.dispose();
    sessions.dispose();
    dio.close(force: true);
    await db.close();
  });
  test(
    'hour prompt is local exactly once and survives repository recreation',
    () async {
      expect(
        await repo.claimPrompt(
          owner,
          session,
          now.add(const Duration(minutes: 59)),
          visible: () => true,
        ),
        isFalse,
      );
      expect(
        await repo.claimPrompt(
          owner,
          session,
          now.add(const Duration(hours: 1)),
          visible: () => false,
        ),
        isFalse,
      );
      expect(
        await repo.claimPrompt(
          owner,
          session,
          now.add(const Duration(hours: 1)),
          visible: () => true,
        ),
        isTrue,
      );
      repo.dispose();
      repo = NoBiteRepository(db, ApiClient(dio), context: () => access);
      expect(
        await repo.claimPrompt(
          owner,
          session,
          now.add(const Duration(hours: 2)),
          visible: () => true,
        ),
        isFalse,
      );
      expect(keys, isEmpty);
      expect(gets, 0);
    },
  );
  test(
    'an explicit bite press suppresses the prompt even after undo',
    () async {
      await sessions.recordBite(owner, session, eventId: eventId(1));
      await sessions.cancelEvent(owner, session, eventId(1), baseVersion: 1);
      expect(
        await repo.claimPrompt(
          owner,
          session,
          now.add(const Duration(hours: 1)),
          visible: () => true,
        ),
        isFalse,
      );
      expect(keys, isEmpty);
    },
  );
  test('catch does not impersonate an explicit bite-button press', () async {
    await sessions.recordCatch(owner, session, eventId: eventId(2));
    expect(
      await repo.claimPrompt(
        owner,
        session,
        now.add(const Duration(hours: 1)),
        visible: () => true,
      ),
      isTrue,
    );
  });
  test('completed session never prompts or starts a paid request', () async {
    now = now.add(const Duration(hours: 2));
    await sessions.complete(owner, session);
    expect(
      await repo.claimPrompt(owner, session, now, visible: () => true),
      isFalse,
    );
    expect(await repo.start(owner, session, 'en'), isNull);
    expect(keys, isEmpty);
  });
  test('explicit analysis persists a free result; '
      'polling never posts again', () async {
    final id = (await repo.start(owner, session, 'en'))!;
    expect(keys, [id]);
    await repo.poll(owner, id);
    final saved = (await repo.read(owner, id))!;
    expect(saved.answer!.advice.single.title, 'Try another tactic');
    await repo.poll(owner, id);
    expect(keys, [id]);
    expect(gets, 1);
    now = now.add(const Duration(hours: 1));
    await sessions.complete(owner, session);
    expect((await repo.watch(owner, session).first).single.answer, isNotNull);
  });
  test(
    'uncertain delivery retains the key and needs an explicit recovery',
    () async {
      uncertain = true;
      final id = (await repo.start(owner, session, 'en'))!;
      expect((await repo.read(owner, id))!.phase, 'uncertain');
      await repo.poll(owner, id);
      expect(keys, [id]);
      expect(gets, 0);
      uncertain = false;
      expect(await repo.start(owner, session, 'en'), id);
      expect(keys, [id, id]);
      await repo.poll(owner, id);
      expect((await repo.read(owner, id))!.answer, isNotNull);
    },
  );
  test(
    'another owner and unverified account cannot read or send a paid analysis',
    () async {
      final id = (await repo.start(owner, session, 'en'))!;
      access = const MediaOwnerContext(
        ownerId: '10000000-0000-4000-8000-000000000002',
        cloudAllowed: true,
        sessionEpoch: 2,
      );
      repo.invalidate();
      expect(await repo.read(owner, id), isNull);
      expect(await repo.start(owner, session, 'en'), isNull);
      expect(keys, [id]);
    },
  );
  test(
    'guest prompt transfers only with the existing fishing adoption',
    () async {
      await (db.delete(
        db.syncState,
      )..where((r) => r.key.equals('account'))).go();
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      access = const MediaOwnerContext(
        ownerId: 'guest',
        cloudAllowed: false,
        sessionEpoch: 2,
      );
      repo.invalidate();
      final guest = (await sessions.startOrResume(
        'guest',
        FishingStartInput(placeName: 'Guest shore'),
      ))!.session;
      expect(
        await repo.claimPrompt(
          'guest',
          guest.id,
          now.add(const Duration(hours: 1)),
          visible: () => true,
        ),
        isTrue,
      );
      expect(await repo.start('guest', guest.id, 'en'), isNull);
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': owner, 'email_verified': true}),
            ),
          );
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 3,
      );
      repo.invalidate();
      await FishingSessionsGuestData(
        db,
        clock: () => now,
      ).transferTo(owner, keepActiveSessionId: session);
      final prompt =
          await (db.select(db.syncState)..where(
                (r) => r.key.equals('no-bite-prompt/v1/$owner/${guest.id}'),
              ))
              .getSingleOrNull();
      expect(prompt?.value, '1');
      final old =
          await (db.select(db.syncState)..where(
                (r) => r.key.equals('no-bite-prompt/v1/guest/${guest.id}'),
              ))
              .getSingleOrNull();
      expect(old, isNull);
      expect(keys, isEmpty);
    },
  );
  test(
    'explicit recovery retains the original selected point and request key',
    () async {
      var point = <String, Object?>{
        'waterbody_id': null,
        'selected_point': {'latitude': 61.25, 'longitude': 24.5},
      };
      repo.dispose();
      repo = NoBiteRepository(
        db,
        ApiClient(dio),
        context: () => access,
        selection: (_, _) async => point,
      );
      uncertain = true;
      final id = (await repo.start(owner, session, 'en'))!;
      point = {'waterbody_id': null, 'selected_point': null};
      uncertain = false;
      expect(await repo.start(owner, session, 'en'), id);
      expect(keys, [id, id]);
      expect(bodies[1], bodies[0]);
      expect((bodies[0]! as Map<String, Object?>)['context'], {
        'waterbody_id': null,
        'selected_point': {'latitude': 61.25, 'longitude': 24.5},
      });
    },
  );
  test('unsynchronized events block a new paid request', () async {
    await sessions.recordBite(owner, session, eventId: eventId(88));
    expect(await repo.sourceReady(owner, session), isFalse);
    await expectLater(
      repo.start(owner, session, 'en'),
      throwsA(isA<NoBiteSyncPending>()),
    );
    expect(keys, isEmpty);
  });
  test('unverified account cannot create a paid request', () async {
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner, 'email_verified': false}),
          ),
        );
    expect(await repo.start(owner, session, 'en'), isNull);
    expect(keys, isEmpty);
  });
  test('late response after logout cannot enter local storage', () async {
    final id = (await repo.start(owner, session, 'en'))!;
    delay = Completer<void>();
    final poll = repo.poll(owner, id);
    for (var i = 0; i < 20 && gets == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    access = const MediaOwnerContext.none();
    repo.invalidate();
    delay!.complete();
    await poll;
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 3,
    );
    repo.invalidate();
    expect((await repo.read(owner, id))!.result, isNull);
  });
  test('foreign operation id is terminal; '
      'poll never publishes or retries it', () async {
    final id = (await repo.start(owner, session, 'en'))!;
    invalid = true;
    await repo.poll(owner, id);
    expect((await repo.read(owner, id))!.phase, 'failed');
    expect((await repo.read(owner, id))!.answer, isNull);
    await repo.poll(owner, id);
    expect(gets, 1);
  });
}
