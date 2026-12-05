import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/favorites/data/favorite_sync_handler.dart';
import 'package:fishtactix/features/favorites/data/favorites_guest_data.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:flutter_test/flutter_test.dart';

const userId = '11111111-1111-1111-1111-111111111111';
const lake = '22222222-2222-2222-2222-222222222222';

void main() {
  late AppDatabase db;
  late FavoritesRepository repo;
  late int syncRequests;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    syncRequests = 0;
    repo = FavoritesRepository(
      db,
      SyncQueue(db),
      () => syncRequests++,
      clock: () => DateTime.utc(2026, 11, 30, 12),
    );
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': userId}),
          ),
        );
  });

  tearDown(() => db.close());

  Future<List<Map<String, Object?>>> queued() async => [
    for (final op in await db.select(db.outbox).get())
      {'entity': op.entity, 'id': op.recordId, 'data': jsonDecode(op.data)},
  ];

  test('a guest keeps favourites on the phone only', () async {
    await repo.setFavorite(
      guestUserId,
      waterbodyId: lake,
      favorite: true,
      name: 'Kyyvesi',
    );

    expect((await repo.watch(guestUserId).first).single.name, 'Kyyvesi');
    expect(await queued(), isEmpty);
    expect(syncRequests, 0);
  });

  test('a new favourite asks for its depth grid, a removal does not', () async {
    final added = <String>[];
    final hooked = FavoritesRepository(
      db,
      SyncQueue(db),
      () {},
      onAdded: (id, _, _) => added.add(id),
    );
    await hooked.setFavorite(guestUserId, waterbodyId: lake, favorite: true);
    await hooked.setFavorite(guestUserId, waterbodyId: lake, favorite: false);
    expect(added, [lake]);
  });

  test('an account queues the final state for sync', () async {
    await repo.setFavorite(userId, waterbodyId: lake, favorite: true);
    expect(await repo.watchIsFavorite(userId, lake).first, isTrue);
    await repo.setFavorite(userId, waterbodyId: lake, favorite: false);

    expect(await repo.watchIsFavorite(userId, lake).first, isFalse);
    // Both edits merge into one pending operation with the last state.
    expect(await queued(), [
      {
        'entity': 'favorite_waterbody',
        'id': lake,
        'data': {'favorite': false},
      },
    ]);
    expect(syncRequests, 2);
  });

  test('server changes add and remove local favourites', () async {
    final handler = FavoriteSyncHandler(db);
    await handler.applyRemote(
      const SyncChange(
        entity: 'favorite_waterbody',
        id: lake,
        version: 1,
        deleted: false,
        data: {
          'favorite': true,
          'name': 'Kyyvesi',
          'latitude': 62.0,
          'longitude': 27.08,
          'added_at': '2026-11-29T10:00:00Z',
        },
      ),
    );
    final saved = (await repo.watch(userId).first).single;
    expect(saved.name, 'Kyyvesi');
    expect(saved.latitude, 62.0);
    expect(saved.addedAt, DateTime.utc(2026, 11, 29, 10));

    await handler.applyRemote(
      const SyncChange(
        entity: 'favorite_waterbody',
        id: lake,
        version: 2,
        deleted: true,
        data: null,
      ),
    );
    expect(await repo.watch(userId).first, isEmpty);
  });

  test('guest favourites move to the account with consent', () async {
    await repo.setFavorite(
      guestUserId,
      waterbodyId: lake,
      favorite: true,
      name: 'Kyyvesi',
    );
    final guest = FavoritesGuestData(db);
    expect(await guest.hasData(), isTrue);

    await guest.transferTo(userId);

    expect(await repo.watch(guestUserId).first, isEmpty);
    expect((await repo.watch(userId).first).single.name, 'Kyyvesi');
    expect(await queued(), [
      {
        'entity': 'favorite_waterbody',
        'id': lake,
        'data': {'favorite': true},
      },
    ]);
  });
}
