import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/fishing_pressure/data/pressure_consent.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = '10000000-0000-4000-8000-000000000001';
  late AppDatabase db;
  late SyncQueue queue;
  late PressureConsentRepository repo;
  late PressureConsentSyncHandler handler;
  late MediaOwnerContext access;
  late int syncs;
  SyncChange remote(bool enabled, int version) => SyncChange(
    entity: pressureConsentEntity,
    id: owner,
    version: version,
    deleted: false,
    data: {'enabled': enabled},
  );
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    queue = SyncQueue(db);
    handler = PressureConsentSyncHandler(db);
    access = const MediaOwnerContext(
      ownerId: owner,
      cloudAllowed: true,
      sessionEpoch: 1,
    );
    syncs = 0;
    repo = PressureConsentRepository(db, queue, () => access, () => syncs++);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner, 'email_verified': true}),
          ),
        );
  });
  tearDown(() => db.close());

  test(
    'starts off and requires the first server state before an explicit grant',
    () async {
      expect((await repo.read(owner)).enabled, isFalse);
      expect(await repo.setEnabled(owner, true), isFalse);
      expect(await queue.due(), isEmpty);
      await handler.applyRemote(remote(false, 1));
      expect(await repo.setEnabled(owner, true), isTrue);
      final pending = await repo.read(owner);
      expect(pending.enabled, isTrue);
      expect(pending.pending, isTrue);
      expect(syncs, 1);
      final op = (await queue.due()).single;
      expect(op.entity, pressureConsentEntity);
      expect(op.baseVersion, 1);
      await handler.onApplied(op, 2, {'enabled': true});
      await queue.remove(op);
      expect((await repo.read(owner)).pending, isFalse);
      expect((await repo.read(owner)).enabled, isTrue);
    },
  );

  test('keeps offline revocation across restarts and late responses', () async {
    await handler.applyRemote(remote(false, 1));
    await repo.setEnabled(owner, true);
    final grant = (await queue.due()).single;
    await queue.markProcessing([grant]);
    await repo.setEnabled(owner, false);
    await handler.onApplied(grant, 2, {'enabled': true});
    await queue.remove(grant);
    final restarted = PressureConsentRepository(db, queue, () => access, () {});
    final saved = await restarted.read(owner);
    expect(saved.enabled, isFalse);
    expect(saved.pending, isTrue);
    final revoke = (await queue.due()).single;
    await handler.onApplied(revoke, 3, {'enabled': false});
    await queue.remove(revoke);
    expect((await restarted.read(owner)).enabled, isFalse);
    expect((await restarted.read(owner)).pending, isFalse);
  });

  test(
    'never automatically rebases a stale grant over another device revocation',
    () async {
      await handler.applyRemote(remote(true, 2));
      await repo.setEnabled(owner, true);
      final op = (await queue.due()).single;
      expect(await handler.onConflict(op, 3, {'enabled': false}), isNull);
      await queue.remove(op);
      final state = await repo.read(owner);
      expect(state.enabled, isFalse);
      expect(state.conflict, isTrue);
      expect(await repo.setEnabled(owner, true), isTrue);
      expect((await queue.due()).single.baseVersion, 3);
    },
  );

  test(
    'rejects guests foreign actors and session ending without changing consent',
    () async {
      await handler.applyRemote(remote(false, 1));
      access = const MediaOwnerContext(
        ownerId: 'guest',
        cloudAllowed: false,
        sessionEpoch: 2,
      );
      expect(await repo.setEnabled(owner, true), isFalse);
      access = const MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 3,
      );
      expect(await repo.setEnabled('foreign', false), isFalse);
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'session_ending', value: '1'));
      expect(await repo.setEnabled(owner, true), isFalse);
      expect(await queue.due(), isEmpty);
      expect(syncs, 0);
    },
  );
  test('retains withdrawal after actual sign-out cleanup', () async {
    await handler.applyRemote(remote(true, 2));
    await repo.setEnabled(owner, false);
    await db.clearAll();
    final saved = await repo.read(owner);
    expect(saved.enabled, isFalse);
    expect(saved.pending, isTrue);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner, 'email_verified': true}),
          ),
        );
    await handler.preparePush();
    final restored = (await queue.due()).single;
    expect(jsonDecode(restored.data), {'enabled': false});
    expect(restored.baseVersion, 2);
    await handler.onApplied(restored, 3, {'enabled': false});
    await queue.remove(restored);
    expect((await repo.read(owner)).pending, isFalse);
  });
  test(
    'does not recreate rejected consent operations in a push loop',
    () async {
      await handler.applyRemote(remote(false, 1));
      await repo.setEnabled(owner, true);
      final op = (await queue.due()).single;
      await queue.markFailed(op, 'validation_failed');
      final SyncEntityHandler current = handler;
      if (current is SyncRejectionObserver) {
        await (current as SyncRejectionObserver).onRejected(
          op,
          'validation_failed',
        );
      }
      await handler.preparePush();
      expect(await queue.due(), isEmpty);
      expect((await repo.read(owner)).failed, isTrue);
    },
  );
}
