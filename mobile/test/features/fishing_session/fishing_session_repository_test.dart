// Descriptive test names distinguish source and privacy regressions.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';

import '../recommendations/recommendation_fixtures.dart' show delivery;
import '../weather/weather_fixtures.dart';

const fishingAccountA = '00000000-0000-4000-8000-000000000001';
const fishingAccountB = '00000000-0000-4000-8000-000000000002';
void main() {
  late AppDatabase db;
  late FishingSessionRepository repo;
  late String? owner;
  late int epoch;
  late DateTime now;
  Future<void> context(String? id, {String? generation}) async {
    owner = id;
    epoch++;
    await db.transaction(() async {
      await (db.delete(db.syncState)..where(
            (r) => r.key.isIn([
              'account',
              'guest_mode',
              'session_ending',
              'session_generation',
            ]),
          ))
          .go();
      if (id == 'guest') {
        await db
            .into(db.syncState)
            .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      } else if (id != null) {
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': id}),
              ),
            );
      }
      if (generation != null) {
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'session_generation',
                value: generation,
              ),
            );
      }
    });
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    epoch = 0;
    owner = null;
    now = DateTime.utc(2026, 11, 30, 13, 30);
    repo = FishingSessionRepository(
      db,
      isOwner: (id) => owner == id,
      epoch: () => epoch,
      clock: () => now,
    );
    await context('guest');
  });
  tearDown(() async {
    repo.dispose();
    await db.close();
  });
  FishingStartInput manual() =>
      FishingStartInput(placeName: 'Private synthetic place');
  test('offline start is atomic and repeated/concurrent starts resume the one active session', () async {
    final results = await Future.wait(
      List.generate(3, (_) => repo.startOrResume('guest', manual())),
    );
    expect(results.where((r) => r!.created), hasLength(1));
    expect(results.map((r) => r!.session.id).toSet(), hasLength(1));
    expect(await db.select(db.fishingSessions).get(), hasLength(1));
    expect(await db.select(db.outbox).get(), isEmpty);
    final first = results.first!.session;
    expect(first.input.point, isNull);
    expect(
      first.initialSnapshot.sections.keys.toSet(),
      FishingInitialSnapshot.keys.toSet(),
    );
    expect(first.initialSnapshot.sections['weather']!.status, 'no_data');
    now = now.add(const Duration(minutes: 3));
    final resumed = (await repo.startOrResume(
      'guest',
      FishingStartInput(placeName: 'Changed input'),
    ))!;
    expect(resumed.session.input.placeName, first.input.placeName);
    expect(
      resumed.session.initialSnapshot.toJson(),
      first.initialSnapshot.toJson(),
    );
    final completed = (await repo.complete('guest', first.id))!;
    expect(completed.status, 'completed');
    expect(completed.durationSeconds, 180);
    expect(completed.initialSnapshot.toJson(), first.initialSnapshot.toJson());
    now = now.add(const Duration(minutes: 1));
    expect(
      (await repo.complete('guest', first.id))!.toJson(),
      completed.toJson(),
    );
    expect((await repo.startOrResume('guest', manual()))!.created, isTrue);
    expect(await repo.watchAll('guest').first, hasLength(2));
  });
  test(
    'a backwards device clock cannot manufacture a completion time',
    () async {
      final first = (await repo.startOrResume('guest', manual()))!.session;
      now = now.subtract(const Duration(seconds: 1));
      expect(await repo.complete('guest', first.id), isNull);
      expect((await repo.watchActive('guest').first)?.id, first.id);
    },
  );
  test('fishing records survive logout and background clear but stay isolated until same owner login', () async {
    await context(fishingAccountA, generation: 'A1');
    final first = (await repo.startOrResume(
      fishingAccountA,
      manual(),
    ))!.session;
    await context(null);
    await db.clearAll();
    expect(await db.select(db.fishingSessions).get(), hasLength(1));
    expect(await repo.watchAll(fishingAccountA).first, isEmpty);
    await context(fishingAccountB, generation: 'B1');
    expect(await repo.watchAll(fishingAccountA).first, isEmpty);
    expect(await repo.complete(fishingAccountA, first.id), isNull);
    expect(await repo.watchAll(fishingAccountB).first, isEmpty);
    await context(fishingAccountA, generation: 'A2');
    expect((await repo.watchActive(fishingAccountA).first)?.id, first.id);
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'session_ending', value: '1'));
    expect(await repo.startOrResume(fishingAccountA, manual()), isNull);
    expect(await repo.watchAll(fishingAccountA).first, isEmpty);
    await db.clearAll();
    await context(fishingAccountA, generation: 'A3');
    expect((await repo.watchActive(fishingAccountA).first)?.id, first.id);
  });
  test(
    'a transition and same-owner ABA during local capture cancels the write',
    () async {
      final racing = FishingSessionRepository(
        db,
        isOwner: (id) => owner == id,
        epoch: () => epoch,
        clock: () {
          owner = null;
          epoch++;
          owner = 'guest';
          epoch++;
          return now;
        },
      );
      expect(await racing.startOrResume('guest', manual()), isNull);
      expect(await db.select(db.fishingSessions).get(), isEmpty);
      racing.dispose();
      repo.dispose();
      expect(await repo.startOrResume('guest', manual()), isNull);
    },
  );
  Future<void> weather({
    GridPoint point = const GridPoint(61, 24),
    Map<String, Object?>? payload,
  }) async {
    await db
        .into(db.weatherSnapshots)
        .insertOnConflictUpdate(
          WeatherSnapshotsCompanion.insert(
            kind: 'forecast',
            latitude: point.latitude,
            longitude: point.longitude,
            payload: jsonEncode(payload ?? forecastData()),
            fetchedAt: now.subtract(const Duration(minutes: 5)),
          ),
        );
  }

  test('copies matching source forecast/pressure immutably without any temperature model', () async {
    await weather();
    final first = (await repo.startOrResume(
      'guest',
      FishingStartInput(point: const GridPoint(61.001, 24.001)),
    ))!.session;
    final snapshot = first.initialSnapshot;
    expect(snapshot.sections['weather']!.status, 'cached');
    expect(snapshot.sections['pressure']!.data!['value_pa'], 102310);
    expect(snapshot.sections['hydrology']!.status, 'no_data');
    expect(snapshot.sections['weather']!.scope!['point'], {
      'latitude': 61.0,
      'longitude': 24.0,
      'precision': 'grid_0.01_degree',
    });
    final data = snapshot.sections['weather']!.data!;
    expect(
      () =>
          ((data['forecast']! as Map<String, Object?>)['provider']!
                  as Map<String, Object?>)['id'] =
              'changed',
      throwsUnsupportedError,
    );
    expect(
      () =>
          ((data['forecast']! as Map<String, Object?>)['hours']!
                  as List<Object?>)
              .add(null),
      throwsUnsupportedError,
    );
    await db.delete(db.weatherSnapshots).go();
    final reloaded = (await repo.watchById('guest', first.id).first)!;
    expect(reloaded.initialSnapshot.toJson(), snapshot.toJson());
  });
  test('rejects wrong-point, invalid and out-of-time cache instead of borrowing a nearby sample', () async {
    await weather(point: const GridPoint(62, 24));
    var start = (await repo.startOrResume(
      'guest',
      FishingStartInput(point: const GridPoint(61, 24)),
    ))!;
    expect(
      start.session.initialSnapshot.sections['weather']!.status,
      'no_data',
    );
    await repo.complete('guest', start.session.id);
    final raw = forecastData();
    raw['updated_at'] = '2026-12-01T00:00:00Z';
    await weather(payload: raw);
    start = (await repo.startOrResume(
      'guest',
      FishingStartInput(point: const GridPoint(61, 24)),
    ))!;
    expect(
      start.session.initialSnapshot.sections['weather']!.status,
      'no_data',
    );
    await repo.complete('guest', start.session.id);
    await weather();
    now = now.add(const Duration(hours: 2));
    start = (await repo.startOrResume(
      'guest',
      FishingStartInput(point: const GridPoint(61, 24)),
    ))!;
    expect(
      start.session.initialSnapshot.sections['weather']!.reason,
      'outside_sample_time',
    );
  });
  test('uses an available hourly source sample after cached current hour but never interpolates six-hour gaps', () async {
    final raw = forecastData();
    final current = raw['current']! as Map<String, Object?>;
    raw['hours'] = [
      for (final hour in [13, 14, 15])
        {
          ...current,
          'time': '2026-11-30T$hour:00:00Z',
          'sea_level_pressure_pa': hour * 1000,
        },
    ];
    await weather(payload: raw);
    now = DateTime.utc(2026, 11, 30, 14, 30);
    final start = (await repo.startOrResume(
      'guest',
      FishingStartInput(point: const GridPoint(61, 24)),
    ))!;
    expect(
      start.session.initialSnapshot.sections['pressure']!.data!['value_pa'],
      14000,
    );
    await repo.complete('guest', start.session.id);
    raw['hours'] = [
      {...current, 'time': '2026-11-30T14:00:00Z'},
      {...current, 'time': '2026-11-30T20:00:00Z'},
    ];
    raw['current'] = {...current, 'time': '2026-11-30T14:00:00Z'};
    await weather(payload: raw);
    final sparse = (await repo.startOrResume(
      'guest',
      FishingStartInput(point: const GridPoint(61, 24)),
    ))!;
    expect(
      sparse.session.initialSnapshot.sections['weather']!.status,
      'no_data',
    );
  });
  test('moon keeps the exact source UTC calendar date and never substitutes a remote date', () async {
    Future<void> moon(String date) async {
      await db
          .into(db.weatherSnapshots)
          .insertOnConflictUpdate(
            WeatherSnapshotsCompanion.insert(
              kind: 'astronomy',
              latitude: 61,
              longitude: 24,
              payload: jsonEncode(astronomyData(date)),
              fetchedAt: now.subtract(const Duration(minutes: 1)),
            ),
          );
    }

    await moon('2026-11-30');
    final first = (await repo.startOrResume(
      'guest',
      FishingStartInput(
        point: const GridPoint(61, 24),
        timezone: 'Pacific/Kiritimati',
      ),
    ))!;
    expect(first.session.initialSnapshot.sections['moon']!.status, 'cached');
    expect(
      first.session.initialSnapshot.sections['moon']!.scope!['calendar_basis'],
      'source_utc_calendar_date',
    );
    await repo.complete('guest', first.session.id);
    await moon('2026-12-01');
    final future = (await repo.startOrResume(
      'guest',
      FishingStartInput(
        point: const GridPoint(61, 24),
        timezone: 'Pacific/Kiritimati',
      ),
    ))!;
    expect(
      future.session.initialSnapshot.sections['moon']!.reason,
      'outside_calendar_date',
    );
  });
  test('recommendation requires the same owner and full scope and an unexpired checked answer', () async {
    await context(fishingAccountA);
    const waterbody = '00000000-0000-4000-8000-000000000003';
    final scope = RecommendationScope(
      userId: fishingAccountA,
      waterbodyId: waterbody,
      date: RecommendationScope.day(now.toLocal()),
      timezone: 'UTC',
      language: 'en',
    );
    final raw = delivery(until: '2026-11-30T14:00:00Z');
    raw['checked_at'] = '2026-11-30T13:00:00Z';
    await db
        .into(db.recommendationSnapshots)
        .insert(
          RecommendationSnapshotsCompanion.insert(
            userId: fishingAccountA,
            scopeKey: scope.key,
            payload: Value(jsonEncode(raw)),
            isCurrent: const Value(true),
            checkedAt: now.subtract(const Duration(minutes: 5)),
          ),
        );
    final first = (await repo.startOrResume(
      fishingAccountA,
      FishingStartInput(
        waterbodyId: waterbody,
        timezone: 'UTC',
        language: 'en',
      ),
    ))!;
    expect(
      first.session.initialSnapshot.sections['recommendation']!.status,
      'cached',
    );
    await repo.complete(fishingAccountA, first.session.id);
    final language = (await repo.startOrResume(
      fishingAccountA,
      FishingStartInput(
        waterbodyId: waterbody,
        timezone: 'UTC',
        language: 'ru',
      ),
    ))!;
    expect(
      language.session.initialSnapshot.sections['recommendation']!.status,
      'no_data',
    );
    await repo.complete(fishingAccountA, language.session.id);
    now = DateTime.utc(2026, 11, 30, 15);
    final expired = (await repo.startOrResume(
      fishingAccountA,
      FishingStartInput(
        waterbodyId: waterbody,
        timezone: 'UTC',
        language: 'en',
      ),
    ))!;
    expect(
      expired.session.initialSnapshot.sections['recommendation']!.reason,
      'not_current',
    );
    await context(fishingAccountB);
    final foreign = (await repo.startOrResume(
      fishingAccountB,
      FishingStartInput(
        waterbodyId: waterbody,
        timezone: 'UTC',
        language: 'en',
      ),
    ))!;
    expect(
      foreign.session.initialSnapshot.sections['recommendation']!.status,
      'no_data',
    );
  });
  for (final keepGuest in [true, false]) {
    test(
      'guest consent resolves two active records explicitly and preserves both ($keepGuest)',
      () async {
        final guest = (await repo.startOrResume('guest', manual()))!.session;
        await context(fishingAccountA, generation: 'A');
        final account = (await repo.startOrResume(
          fishingAccountA,
          manual(),
        ))!.session;
        final handler = FishingSessionsGuestData(
          db,
          clock: () => now.add(const Duration(minutes: 5)),
        );
        expect(
          (await handler.transferConflict(fishingAccountA))?.guest.id,
          guest.id,
        );
        expect(
          () => handler.transferTo(fishingAccountA),
          throwsA(isA<FishingTransferConflictException>()),
        );
        expect(await db.select(db.fishingSessions).get(), hasLength(2));
        await handler.transferTo(
          fishingAccountA,
          keepActiveSessionId: keepGuest ? guest.id : account.id,
        );
        final rows = await repo.watchAll(fishingAccountA).first;
        expect(rows, hasLength(2));
        expect(
          rows.where((r) => r.status == 'active').single.id,
          keepGuest ? guest.id : account.id,
        );
        expect(
          rows.where((r) => r.status == 'completed').single.durationSeconds,
          300,
        );
        expect(
          rows.firstWhere((r) => r.id == guest.id).initialSnapshot.toJson(),
          guest.initialSnapshot.toJson(),
        );
        expect(await handler.hasData(), isFalse);
        expect(await db.select(db.outbox).get(), isEmpty);
      },
    );
  }
  test('stale conflict choice, corrupted ownership and guest discard never overwrite account records', () async {
    final guest = (await repo.startOrResume('guest', manual()))!.session;
    await context(fishingAccountA);
    final handler = FishingSessionsGuestData(db, clock: () => now);
    expect(
      () => handler.transferTo(fishingAccountA, keepActiveSessionId: guest.id),
      throwsA(isA<FishingTransferConflictException>()),
    );
    expect(await handler.hasData(), isTrue);
    await handler.transferTo(fishingAccountA);
    expect((await repo.watchAll(fishingAccountA).first).single.id, guest.id);
    await context('guest');
    await repo.startOrResume('guest', manual());
    await handler.discard();
    expect(await handler.hasData(), isFalse);
    expect(await db.select(db.fishingSessions).get(), hasLength(1));
  });
  test(
    'database boundary forbids a second active record for one owner',
    () async {
      await repo.startOrResume('guest', manual());
      final row = (await db.select(db.fishingSessions).get()).single;
      await expectLater(
        db
            .into(db.fishingSessions)
            .insert(
              row
                  .toCompanion(true)
                  .copyWith(
                    id: const Value('00000000-0000-4000-8000-000000000099'),
                  ),
            ),
        throwsException,
      );
      expect(await db.select(db.fishingSessions).get(), hasLength(1));
    },
  );
  test('corrupted guest binding fails without exposure or transfer', () async {
    final guest = (await repo.startOrResume('guest', manual()))!.session;
    await context(fishingAccountA);
    await repo.startOrResume(fishingAccountA, manual());
    final payload = guest.toJson();
    payload['owner_id'] = fishingAccountB;
    await (db.update(db.fishingSessions)
          ..where((r) => r.ownerId.equals('guest')))
        .write(FishingSessionsCompanion(payload: Value(jsonEncode(payload))));
    final handler = FishingSessionsGuestData(db, clock: () => now);
    await expectLater(
      handler.transferConflict(fishingAccountA),
      throwsA(isA<FishingTransferConflictException>()),
    );
    await expectLater(
      handler.transferTo(fishingAccountA, keepActiveSessionId: guest.id),
      throwsA(isA<FishingTransferConflictException>()),
    );
    await expectLater(
      handler.transferTo('guest'),
      throwsA(isA<FishingTransferConflictException>()),
    );
    expect(await db.select(db.fishingSessions).get(), hasLength(2));
  });
  test(
    'does not borrow an anchor or depths from mismatched waterbody metadata',
    () async {
      const id = '00000000-0000-4000-8000-000000000004';
      await db
          .into(db.waterbodyCards)
          .insert(
            WaterbodyCardsCompanion.insert(
              id: id,
              outline: '{}',
              minLatitude: 60,
              minLongitude: 23,
              maxLatitude: 62,
              maxLongitude: 25,
              depths: jsonEncode({
                'mode': 'B',
                'mean_depth': {'value_m': 3},
                'zones': <String, Object?>{},
              }),
              details: Value(
                jsonEncode({
                  'id': fishingAccountB,
                  'kind': 'lake',
                  'centroid': {'latitude': 61, 'longitude': 24},
                }),
              ),
              weather: Value(jsonEncode(forecastData())),
              weatherFetchedAt: Value(now),
              fetchedAt: now,
              viewedAt: now,
            ),
          );
      final result = (await repo.startOrResume(
        'guest',
        FishingStartInput(waterbodyId: id),
      ))!;
      expect(
        result.session.initialSnapshot.sections['weather']!.status,
        'no_data',
      );
      expect(
        result.session.initialSnapshot.sections['depths']!.status,
        'no_data',
      );
    },
  );
  test(
    'requires place context and rejects mismatched persisted identities',
    () async {
      expect(FishingStartInput.new, throwsFormatException);
      expect(
        () => FishingStartInput(point: const GridPoint(double.nan, 0)),
        throwsFormatException,
      );
      final session = (await repo.startOrResume('guest', manual()))!.session;
      await (db.update(db.fishingSessions)
            ..where((r) => r.id.equals(session.id)))
          .write(const FishingSessionsCompanion(version: Value(2)));
      expect(await repo.watchAll('guest').first, isEmpty);
    },
  );
}
