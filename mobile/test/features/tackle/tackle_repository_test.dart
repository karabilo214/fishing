import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/tackle/data/tackle_guest_data.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/data/tackle_sync_handler.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = '00000000-0000-4000-8000-000000000001';
const photo = '00000000-0000-4000-8000-000000000099';
TackleItem item(
  String ownerId, {
  String id = '00000000-0000-4000-8000-000000000002',
  List<String> photos = const [],
}) => TackleItem(
  id: id,
  ownerId: ownerId,
  data: {
    'category': 'rods',
    'name': 'Local rod',
    'photo_ids': photos,
    'created_at': '2026-12-02T12:00:00Z',
    'updated_at': '2026-12-02T12:00:00Z',
  },
);
void main() {
  late AppDatabase db;
  late TackleRepository repo;
  var active = 'guest';
  var epoch = 1;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    active = 'guest';
    epoch = 1;
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    repo = TackleRepository(
      db,
      isOwner: (id) => id == active,
      epoch: () => epoch,
    );
  });
  tearDown(() async => await db.close());
  Future<void> account() async {
    active = owner;
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner}),
          ),
        );
  }

  test('guest manually creates and edits offline without outbox', () async {
    final value = item('guest');
    expect(await repo.create(value), isTrue);
    expect((await repo.watchAll('guest').first).single.name, 'Local rod');
    expect(
      await repo.update(
        'guest',
        value.id,
        (latest) => latest.change({'color': 'green'}),
      ),
      isTrue,
    );
    expect((await repo.watch('guest', value.id).first)!.data['color'], 'green');
    expect(await db.select(db.outbox).get(), isEmpty);
  });
  test(
    'existing-only edit cannot recreate deleted tackle and ABA fails closed',
    () async {
      final value = item('guest');
      await repo.create(value);
      await repo.delete('guest', value.id, deletePhotos: false);
      expect(
        await repo.update(
          'guest',
          value.id,
          (latest) => latest.change({'name': 'late'}),
        ),
        isFalse,
      );
      expect(await repo.create(item(owner)), isFalse);
      expect(await repo.watchAll(owner).first, isEmpty);
    },
  );
  test('account save atomically queues gear and photo upload intent', () async {
    await account();
    final value = item(owner, photos: [photo]);
    await repo.create(value);
    final op = (await SyncQueue(db).due()).single;
    expect(op.entity, 'tackle');
    expect((jsonDecode(op.data) as Map<String, Object?>)['photo_ids'], [photo]);
    final intent = (await db.select(db.tackleMediaIntents).get()).single;
    expect(intent.action, 'upload');
    expect(intent.state, 'pending');
  });
  test('removing all attachments clears obsolete upload intents', () async {
    await account();
    final value = item(owner, photos: [photo]);
    await repo.create(value);
    await repo.update(
      owner,
      value.id,
      (latest) => latest.change({'photo_ids': <String>[]}),
    );
    expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
  });
  test(
    'photo edits replace only this tackle upload intent with latest IDs',
    () async {
      await account();
      const nextPhoto = '00000000-0000-4000-8000-000000000098';
      final value = item(owner, photos: [photo]);
      final other = item(
        owner,
        id: '00000000-0000-4000-8000-000000000003',
        photos: [photo],
      );
      await repo.create(value);
      await repo.create(other);
      final otherIntent = (await db.select(db.tackleMediaIntents).get())
          .singleWhere((row) => row.tackleId == other.id);
      await repo.update(
        owner,
        value.id,
        (latest) => latest.change({
          'photo_ids': [nextPhoto],
        }),
      );
      final rows = await db.select(db.tackleMediaIntents).get();
      expect(rows, hasLength(2));
      expect(
        jsonDecode(
          rows.singleWhere((row) => row.tackleId == value.id).photoIds,
        ),
        [nextPhoto],
      );
      expect(
        rows.singleWhere((row) => row.tackleId == other.id).id,
        otherIntent.id,
      );
    },
  );
  test(
    'photo prerequisite fails closed and deletion can always be sent',
    () async {
      await account();
      final value = item(owner, photos: [photo]);
      await repo.create(value);
      final op = (await SyncQueue(db).due()).single;
      expect(await TackleSyncHandler(db).canPush(op), isFalse);
      expect(
        await TackleSyncHandler(
          db,
          photosReady: (id, ids) async => id == owner && ids.single == photo,
        ).canPush(op),
        isTrue,
      );
      await repo.delete(owner, value.id, deletePhotos: true);
      final deletion = (await SyncQueue(db).due()).single;
      expect(await TackleSyncHandler(db).canPush(deletion), isTrue);
    },
  );
  test(
    'mid-write epoch change rolls back row, outbox and media intent',
    () async {
      await account();
      final guarded = TackleRepository(
        db,
        isOwner: (id) => active == id,
        epoch: () => epoch,
        onChanged: () => epoch++,
      );
      await expectLater(
        guarded.create(item(owner, photos: [photo])),
        throwsFormatException,
      );
      expect(await db.select(db.tackleItems).get(), isEmpty);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
    },
  );
  test('archive and manual availability determine owned selection', () {
    final value = item('guest');
    expect(value.eligible, isTrue);
    expect(value.change({'quantity': 0}).eligible, isFalse);
    expect(value.change({'available': false}).eligible, isFalse);
    expect(value.change({'archived': true}).eligible, isFalse);
    expect(() => value.change({'quantity': -1}), throwsFormatException);
    expect(() => value.change({'length_m': double.nan}), throwsFormatException);
    expect(() => value.change({'category': 'invented'}), throwsFormatException);
  });
  test(
    'shared photo survives deletion and pending delete cannot be attached',
    () async {
      final one = item('guest', photos: [photo]);
      final two = item(
        'guest',
        id: '00000000-0000-4000-8000-000000000003',
        photos: [photo],
      );
      await repo.create(one);
      await repo.create(two);
      await repo.delete('guest', one.id, deletePhotos: true);
      expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
      await repo.delete('guest', two.id, deletePhotos: true);
      final intent = (await db.select(db.tackleMediaIntents).get()).single;
      expect(intent.state, 'ready');
      expect(jsonDecode(intent.photoIds), [photo]);
      await expectLater(repo.create(one), throwsFormatException);
    },
  );
  test(
    'guest collision preserves both identities and queues nothing',
    () async {
      final guest = item('guest', photos: [photo]);
      await repo.create(guest);
      final existing = item(owner).change({'name': 'Existing account tackle'});
      await db
          .into(db.tackleItems)
          .insert(
            TackleItemsCompanion.insert(
              ownerId: owner,
              id: existing.id,
              payload: jsonEncode(existing.toJson()),
              updatedAt: existing.updatedAt,
            ),
          );
      await expectLater(
        TackleGuestData(db).transferTo(owner),
        throwsFormatException,
      );
      final rows = await db.select(db.tackleItems).get();
      expect(rows, hasLength(2));
      final names = rows
          .map(
            (row) => (jsonDecode(row.payload) as Map<String, Object?>)['name'],
          )
          .toSet();
      expect(names, {'Local rod', 'Existing account tackle'});
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
    },
  );

  test(
    'guest consent transfers gear and queues photos without automatic HTTP',
    () async {
      await repo.create(item('guest', photos: [photo]));
      await TackleGuestData(db).transferTo(owner);
      final rows = await db.select(db.tackleItems).get();
      expect(rows.single.ownerId, owner);
      expect((await SyncQueue(db).due()).single.entity, 'tackle');
      expect(
        (await db.select(db.tackleMediaIntents).get()).single.ownerId,
        owner,
      );
    },
  );
  test(
    'sync acceptance preserves newer local edits and conflict merges fields',
    () async {
      await account();
      final value = item(owner);
      await repo.create(value);
      final queue = SyncQueue(db);
      final op = (await queue.due()).single;
      await queue.markProcessing([op]);
      await repo.update(
        owner,
        value.id,
        (latest) => latest.change({'color': 'new green'}),
      );
      final handler = TackleSyncHandler(db);
      await handler.onApplied(op, 1, {...value.toWire(), 'name': 'server'});
      expect(
        (await repo.watch(owner, value.id).first)!.data['color'],
        'new green',
      );
      await handler.onConflict(op, 2, {
        ...value.toWire(),
        'material': 'carbon',
      });
      final pending = (await queue.due()).single;
      expect(
        (jsonDecode(pending.data) as Map<String, Object?>)['color'],
        'new green',
      );
      expect(pending.baseVersion, 2);
    },
  );
  test(
    'delete waits server outcome and readies only actually deleted photos',
    () async {
      await account();
      final value = item(owner, photos: [photo]);
      await repo.create(value);
      await repo.delete(owner, value.id, deletePhotos: true);
      final op = (await SyncQueue(db).due()).single;
      final before = (await db.select(db.tackleMediaIntents).get()).single;
      expect(before.state, 'awaiting_server');
      await TackleSyncHandler(db).onApplied(op, 2, {
        'deleted': true,
        'deleted_photo_ids': <String>[],
        'retained_photo_ids': [photo],
      });
      final after = (await db.select(db.tackleMediaIntents).get()).single;
      expect(after.state, 'ready');
      expect(jsonDecode(after.photoIds), isEmpty);
    },
  );
  test(
    'pending photo deletion survives acknowledgement until a ready outcome',
    () async {
      await account();
      final value = item(owner, photos: [photo]);
      await repo.create(value);
      await repo.delete(owner, value.id, deletePhotos: true);
      final op = (await SyncQueue(db).due()).single;
      final handler = TackleSyncHandler(db);
      await handler.onApplied(op, 2, {
        'deleted': true,
        'deleted_photo_ids': <String>[],
        'pending_photo_ids': [photo],
        'retained_photo_ids': <String>[],
      });
      final pending = (await db.select(db.tackleMediaIntents).get()).single;
      expect(pending.state, 'awaiting_media');
      expect(jsonDecode(pending.photoIds), [photo]);
      expect(
        (jsonDecode(pending.payload) as Map<String, Object?>)['base_version'],
        2,
      );
      await handler.onApplied(op, 3, {
        'deleted': true,
        'deleted_photo_ids': [photo],
        'pending_photo_ids': <String>[],
        'retained_photo_ids': <String>[],
      });
      final ready = (await db.select(db.tackleMediaIntents).get()).single;
      expect(ready.state, 'ready');
      expect(jsonDecode(ready.photoIds), [photo]);
    },
  );
  test(
    'mixed deletion outcome splits ready work and preserves pending UUID',
    () async {
      await account();
      const second = '00000000-0000-4000-8000-000000000098';
      const third = '00000000-0000-4000-8000-000000000097';
      final value = item(owner, photos: [photo, second, third]);
      await repo.create(value);
      await repo.delete(owner, value.id, deletePhotos: true);
      final before = (await db.select(db.tackleMediaIntents).get()).single;
      await applyTacklePhotoDeletionOutcome(db, owner, value.id, 2, {
        'deleted': true,
        'deleted_photo_ids': [photo],
        'pending_photo_ids': <String>[],
        'retained_photo_ids': [third],
      });
      final rows = await db.select(db.tackleMediaIntents).get();
      expect(rows, hasLength(2));
      final pending = rows.singleWhere((row) => row.state == 'awaiting_media');
      final ready = rows.singleWhere((row) => row.state == 'ready');
      expect(pending.id, before.id);
      expect(jsonDecode(pending.photoIds), [second]);
      expect(jsonDecode(ready.photoIds), [photo]);
      await applyTacklePhotoDeletionOutcome(db, owner, value.id, 3, {
        'deleted': true,
        'deleted_photo_ids': [second],
        'pending_photo_ids': <String>[],
        'retained_photo_ids': <String>[],
      });
      final completed = await db.select(db.tackleMediaIntents).get();
      expect(completed.every((row) => row.state == 'ready'), isTrue);
      expect(
        completed.singleWhere((row) => row.id == ready.id).photoIds,
        ready.photoIds,
      );
    },
  );
}
