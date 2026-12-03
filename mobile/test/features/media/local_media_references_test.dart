import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/media/data/local_media_references.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_test/flutter_test.dart';

const photoId = '10000000-0000-4000-8000-000000000001';
const tackleId = '10000000-0000-4000-8000-000000000002';
const sessionId = '10000000-0000-4000-8000-000000000003';
const eventId = '10000000-0000-4000-8000-000000000004';

void main() {
  late AppDatabase db;
  late MediaVault vault;
  late LocalMediaReferences refs;
  late TackleRepository tackle;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    vault = MediaVault(NativeDatabase.memory());
    refs = LocalMediaReferences(db, vault);
    tackle = TackleRepository(
      db,
      isOwner: (id) => id == 'guest',
      epoch: () => 1,
    );
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    final photo = MediaAsset(
      id: photoId,
      ownerId: 'guest',
      purpose: MediaPurpose.fish,
      state: MediaAssetState.ready,
      createdAt: DateTime.utc(2026),
      originalPath: null,
      keepOriginal: true,
      processed: MediaFileManifest(
        path: '$photoId/processed.jpg',
        mime: 'image/jpeg',
        width: 800,
        height: 600,
        bytes: 1234,
        sha256: List.filled(64, 'a').join(),
        targetMet: true,
      ),
    );
    await vault
        .into(vault.vaultAssets)
        .insert(
          VaultAssetsCompanion.insert(
            id: photoId,
            ownerId: 'guest',
            payload: jsonEncode(photo.toJson()),
            updatedAt: DateTime.utc(2026),
          ),
        );
  });
  tearDown(() async {
    await vault.close();
    await db.close();
  });

  TackleItem gear() => TackleItem(
    id: tackleId,
    ownerId: 'guest',
    data: const {
      'category': 'rods',
      'name': 'Fixture rod',
      'photo_ids': [photoId],
      'created_at': '2026-12-03T10:00:00Z',
      'updated_at': '2026-12-03T10:00:00Z',
    },
  );

  Future<void> catchReference({String scope = 'photo'}) async {
    // Minimal persisted identities test cross-feature ownership, not the
    // separate catch payload validator.
    await db.customStatement(
      'INSERT INTO fishing_sessions '
      '(owner_id,id,status,payload,version,started_at) VALUES (?,?,?,?,?,?)',
      ['guest', sessionId, 'active', '{}', 1, 1],
    );
    await db.customStatement(
      'INSERT INTO fishing_events '
      '(owner_id,id,session_id,version,local_ordinal,type,'
      'deleted,occurred_at,payload) '
      'VALUES (?,?,?,?,?,?,?,?,?)',
      ['guest', eventId, sessionId, 1, 1, 'catch', 0, 1, '{}'],
    );
    await db.customStatement(
      'INSERT INTO catch_details '
      '(owner_id,event_id,session_id,version,deleted,payload,'
      'created_at,updated_at) '
      'VALUES (?,?,?,?,?,?,?,?)',
      ['guest', eventId, sessionId, 1, 0, '{}', 1, 1],
    );
    final position = switch (scope) {
      'photo' => 0,
      _ => null,
    };
    await db.customStatement(
      'INSERT INTO catch_photo_links '
      '(owner_id,event_id,media_id,position,scope) VALUES (?,?,?,?,?)',
      ['guest', eventId, photoId, position, scope],
    );
  }

  test(
    'deleting gear preserves a catch photo and queues no image deletion',
    () async {
      await tackle.create(gear());
      await catchReference();
      expect(
        await tackle.delete('guest', tackleId, deletePhotos: true),
        isTrue,
      );
      expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
      var deleted = false;
      expect(
        await refs.deleteLocal('guest', photoId, () async {
          deleted = true;
        }, preserveReferences: true),
        isFalse,
      );
      expect(deleted, isFalse);
    },
  );

  test('AI-only source references protect photos '
      'without adding a gallery photo', () async {
    await catchReference(scope: 'ai_source');
    expect(await refs.usedIds('guest'), {photoId});
    expect(await refs.usedIds('another-owner'), isEmpty);
  });

  test(
    'durable deletion gate blocks new catch and tackle attachments',
    () async {
      await refs.reserveDeletion('guest', photoId);
      final afterRestart = LocalMediaReferences(db, vault);
      await expectLater(
        afterRestart.validateNewAttachments('guest', [
          photoId,
        ], purpose: MediaPurpose.fish),
        throwsFormatException,
      );
      await expectLater(tackle.create(gear()), throwsFormatException);
      expect(await db.select(db.tackleItems).get(), isEmpty);
      await refs.finishDeletion('guest', photoId);
      expect(
        (await refs.validateNewAttachments('guest', [photoId])).single.id,
        photoId,
      );
    },
  );

  test('pending photo deletion allows manual edits to existing gear', () async {
    await tackle.create(gear());
    await refs.reserveDeletion('guest', photoId);
    expect(
      await tackle.update(
        'guest',
        tackleId,
        (old) => old.change({'name': 'Corrected rod'}),
      ),
      isTrue,
    );
    expect(
      (await tackle.watch('guest', tackleId).first)!.name,
      'Corrected rod',
    );
  });

  test('deletion reservations remain readable by owner transfer', () async {
    await refs.reserveDeletion('guest', photoId);
    final row = await db.select(db.mediaDeletionGuards).getSingle();
    expect(row.ownerId, 'guest');
    expect(row.mediaId, photoId);
    expect(row.createdAt.isUtc, isTrue);
  });

  test('legacy cloud deletion jobs also block new attachment', () async {
    await vault
        .into(vault.vaultJobs)
        .insert(
          VaultJobsCompanion.insert(
            assetId: photoId,
            ownerId: 'guest',
            payload: jsonEncode({'delete_requested': true}),
            updatedAt: DateTime.utc(2026),
          ),
        );
    await expectLater(
      refs.validateNewAttachments('guest', [photoId]),
      throwsFormatException,
    );
  });

  test('validation rejects another owner and wrong purpose', () async {
    await expectLater(
      refs.validateNewAttachments('another-owner', [photoId]),
      throwsFormatException,
    );
    await expectLater(
      refs.validateNewAttachments('guest', [
        photoId,
      ], purpose: MediaPurpose.tackle),
      throwsFormatException,
    );
  });

  test(
    'local delete holds main writer lock until file work finishes',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      var attached = false;
      final deletion = refs.deleteLocal('guest', photoId, () async {
        entered.complete();
        await release.future;
        await vault.customStatement('DELETE FROM vault_assets WHERE id = ?', [
          photoId,
        ]);
      }, preserveReferences: true);
      await entered.future;
      final attachment = db.transaction(() async {
        await refs.validateNewAttachments('guest', [photoId]);
        attached = true;
      });
      final checked = expectLater(attachment, throwsFormatException);
      await Future<void>.delayed(Duration.zero);
      expect(attached, isFalse);
      release.complete();
      expect(await deletion, isTrue);
      await checked;
      expect(attached, isFalse);
    },
  );
}
