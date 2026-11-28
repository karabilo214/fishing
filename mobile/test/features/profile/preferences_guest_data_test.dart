import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/profile/data/preferences_guest_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PreferencesGuestData guest;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    guest = PreferencesGuestData(db);
    await guest.prepare();
  });

  tearDown(() => db.close());

  Future<void> change(PreferencesCompanion companion) => (db.update(
    db.preferences,
  )..where((p) => p.userId.equals(guestUserId))).write(companion);

  test('untouched defaults are not worth asking about', () async {
    expect(await guest.hasData(), isFalse);
  });

  test('preparing twice keeps the guest choice', () async {
    await change(const PreferencesCompanion(weightUnit: Value('lb')));
    await guest.prepare();

    final row = await db.select(db.preferences).getSingle();
    expect(row.weightUnit, 'lb');
  });

  test('transfer queues only the changed units for the account', () async {
    await change(
      const PreferencesCompanion(
        temperatureUnit: Value('f'),
        speedUnit: Value('kn'),
      ),
    );
    expect(await guest.hasData(), isTrue);

    await guest.transferTo('user-1');

    final op = await db.select(db.outbox).getSingle();
    expect(op.entity, 'preferences');
    expect(op.recordId, 'user-1');
    expect(op.baseVersion, isNull);
    expect(jsonDecode(op.data), {
      'units': {'temperature': 'f', 'speed': 'kn'},
    });
    expect(await db.select(db.preferences).get(), isEmpty);
  });

  test('discard deletes the guest units without queuing anything', () async {
    await change(const PreferencesCompanion(lengthUnit: Value('ft')));

    await guest.discard();

    expect(await db.select(db.preferences).get(), isEmpty);
    expect(await db.select(db.outbox).get(), isEmpty);
  });
}
