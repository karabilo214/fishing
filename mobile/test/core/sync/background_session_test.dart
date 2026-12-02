import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/auth/serialized_token_store.dart';
import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/background_session.dart';
import 'package:flutter_test/flutter_test.dart';

SessionTokens tokens(String key) => SessionTokens(
  accessToken: 'access-$key',
  accessTokenExpiresAt: DateTime.utc(2030),
  refreshToken: 'refresh-$key',
  refreshTokenExpiresAt: DateTime.utc(2031),
  deviceId: 'device',
);

class DelayedTokenStore extends MemoryTokenStore {
  final entered = Completer<void>();
  final release = Completer<void>();
  bool block = true;
  @override
  Future<SessionTokens?> read() async {
    if (block) {
      block = false;
      entered.complete();
      await release.future;
    }
    return await super.read();
  }
}

void main() {
  test(
    'background session permits rotation and rejects re-entry or logout',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      Future<void> state(String key, String value) => db
          .into(db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(key: key, value: value),
          );
      await state('account', jsonEncode({'id': 'owner'}));
      await state('session_generation', 'first');
      final memory = MemoryTokenStore()..tokens = tokens('first');
      final worker = BackgroundTokenStore(
        memory,
        BackgroundSession(db, 'owner', 'first'),
      );
      expect(
        await worker.replaceIfCurrent(tokens('first'), tokens('rotated')),
        isTrue,
      );
      expect((await worker.read())?.refreshToken, 'refresh-rotated');
      await state('session_generation', 'second');
      await memory.write(tokens('second'));
      var expired = false;
      expect(
        await worker.replaceIfCurrent(
          tokens('rotated'),
          null,
          onCommitted: () async {
            expired = true;
          },
        ),
        isFalse,
      );
      await worker.clear();
      await worker.write(tokens('stale'));
      expect(await worker.read(), isNull);
      expect(memory.tokens?.refreshToken, 'refresh-second');
      expect(expired, isFalse);
      final current = BackgroundTokenStore(
        memory,
        BackgroundSession(db, 'owner', 'second'),
      );
      await state('session_ending', 'true');
      expect(await current.read(), isNull);
      expect(
        await current.replaceIfCurrent(tokens('second'), tokens('stale')),
        isFalse,
      );
      expect(memory.tokens?.refreshToken, 'refresh-second');
    },
  );
  test('serialized refresh cannot overwrite or expire a later login', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final memory = MemoryTokenStore()..tokens = tokens('new');
    final store = SerializedTokenStore(db, memory);
    var expired = false;
    expect(
      await store.replaceIfCurrent(tokens('old'), tokens('rotated')),
      isFalse,
    );
    expect(
      await store.replaceIfCurrent(
        tokens('old'),
        null,
        onCommitted: () async {
          expired = true;
        },
      ),
      isFalse,
    );
    expect(memory.tokens?.refreshToken, 'refresh-new');
    expect(expired, isFalse);
  });
  test(
    'worker credential read holds the generation lock through secure I/O',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': 'owner'}),
            ),
          );
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'session_generation',
              value: 'first',
            ),
          );
      final memory = DelayedTokenStore()..tokens = tokens('first');
      final worker = BackgroundTokenStore(
        memory,
        BackgroundSession(db, 'owner', 'first'),
      );
      final reading = worker.read();
      await memory.entered.future;
      var loginCommitted = false;
      final login = db.transaction(() async {
        await db
            .into(db.syncState)
            .insertOnConflictUpdate(
              SyncStateCompanion.insert(
                key: 'session_generation',
                value: 'second',
              ),
            );
        await memory.write(tokens('second'));
        loginCommitted = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(loginCommitted, isFalse);
      memory.release.complete();
      expect((await reading)?.refreshToken, 'refresh-first');
      await login;
      expect(await worker.read(), isNull);
      expect(memory.tokens?.refreshToken, 'refresh-second');
    },
  );
  test(
    'worker read cannot adopt a new login through a second WAL connection',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'media-session-lock-',
      );
      final file = File('${folder.path}/fixture.sqlite');
      final workerDb = AppDatabase(NativeDatabase.createInBackground(file));
      final loginDb = AppDatabase(NativeDatabase.createInBackground(file));
      addTearDown(() async {
        await workerDb.close();
        await loginDb.close();
        await folder.delete(recursive: true);
      });
      await workerDb.customStatement('PRAGMA journal_mode=WAL');
      await workerDb.customStatement('PRAGMA busy_timeout=5000');
      await workerDb
          .into(workerDb.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': 'owner'}),
            ),
          );
      await workerDb
          .into(workerDb.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'session_generation',
              value: 'first',
            ),
          );
      await loginDb.customStatement('PRAGMA busy_timeout=0');
      final memory = DelayedTokenStore()..tokens = tokens('first');
      final worker = BackgroundTokenStore(
        memory,
        BackgroundSession(workerDb, 'owner', 'first'),
      );
      final reading = worker.read();
      await memory.entered.future;
      Future<void> loginAttempt() => loginDb.transaction(() async {
        await loginDb
            .into(loginDb.syncState)
            .insertOnConflictUpdate(
              SyncStateCompanion.insert(
                key: 'session_generation',
                value: 'second',
              ),
            );
        await memory.write(tokens('second'));
      });
      try {
        // A zero busy timeout makes contention deterministic on both platforms:
        // the second writer must be refused while secure I/O holds the lock.
        await expectLater(
          loginAttempt(),
          throwsA(
            predicate<Object>(
              (error) =>
                  error.toString().contains('SqliteException(5)') &&
                  error.toString().contains('database is locked'),
            ),
          ),
        );
      } finally {
        memory.release.complete();
      }
      expect((await reading)?.refreshToken, 'refresh-first');
      await loginAttempt();
      expect(await worker.read(), isNull);
      expect(memory.tokens?.refreshToken, 'refresh-second');
    },
  );
  for (final stale in [false, true]) {
    test('worker expiry retains photos and only clears its own session '
        '(stale=$stale)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': 'owner'}),
            ),
          );
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'session_generation',
              value: stale ? 'new' : 'old',
            ),
          );
      var retained = false;
      await BackgroundSession(db, 'owner', 'old').endKeepingPhotos(() async {
        retained = true;
        throw StateError('Synthetic pausing failure');
      });
      final account = await (db.select(
        db.syncState,
      )..where((r) => r.key.equals('account'))).getSingleOrNull();
      expect(retained, !stale);
      expect(account != null, stale);
    });
  }
}
