// Synthetic mapped contours and clocks; no device position or network calls.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_completion_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_summary_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/map/domain/waterbody_auto_boundary.dart';
import 'package:flutter_test/flutter_test.dart';

String key(int n) => '10000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
Map<String, Object?> boundary({
  String kind = 'lake',
  List<Object?>? coordinates,
}) {
  final geo = jsonEncode({
    'type': 'MultiPolygon',
    'coordinates':
        coordinates ??
        [
          [
            [
              [0, 0],
              [0.01, 0],
              [0.01, 0.01],
              [0, 0.01],
              [0, 0],
            ],
          ],
        ],
  });
  final sha = sha256.convert(utf8.encode(geo)).toString();
  return {
    'schema_version': 'waterbody-auto-boundary/v1',
    'waterbody_id': key(1),
    'status': 'available',
    'reason': null,
    'kind': kind,
    'source': {'id': 'hydrolakes-v10', 'record': 'synthetic-1'},
    'basis': 'mapped_source_contour',
    'geometry_json': geo,
    'geometry_sha256': sha,
    'revision': sha256
        .convert(
          utf8.encode(
            jsonEncode([key(1), kind, 'hydrolakes-v10', 'synthetic-1', sha]),
          ),
        )
        .toString(),
  };
}

class CompletionWriteInterceptor extends QueryInterceptor {
  Future<void> Function()? beforeGeneration;
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (args.length == 1 && args.single == 'session_generation') {
      final hook = beforeGeneration;
      beforeGeneration = null;
      await hook?.call();
    }
    return await executor.runSelect(statement, args);
  }

  bool rejectCompletionWrite = false;
  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (rejectCompletionWrite &&
        statement.contains('UPDATE "fishing_sessions"')) {
      return 0;
    }
    return await executor.runUpdate(statement, args);
  }

  void Function()? onEvidence;
  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final result = await executor.runInsert(statement, args);
    if (statement.contains('fishing_completion_evidence')) onEvidence?.call();
    return result;
  }
}

void main() => fishingAutoCompletionTests();

void fishingAutoCompletionTests() {
  late AppDatabase db;
  late CompletionWriteInterceptor writes;
  late FishingSessionRepository sessions;
  late FishingAutoCompletionRepository repo;
  late String? owner;
  late int epoch;
  late DateTime now;
  late DateTime base;
  late String session;
  late int seconds;
  Future<void> cache(Map<String, Object?> data) async {
    await db
        .into(db.waterbodyCards)
        .insertOnConflictUpdate(
          WaterbodyCardsCompanion.insert(
            id: key(1),
            outline: '{}',
            minLatitude: 0,
            minLongitude: 0,
            maxLatitude: 0.01,
            maxLongitude: 0.01,
            depths: '{}',
            details: Value(
              jsonEncode({
                'id': key(1),
                'kind': data['kind'],
                'source': data['source'],
                'auto_completion_boundary': data,
              }),
            ),
            fetchedAt: now,
            viewedAt: now,
          ),
        );
  }

  setUp(() async {
    writes = CompletionWriteInterceptor();
    db = AppDatabase(NativeDatabase.memory().interceptWith(writes));
    owner = 'guest';
    epoch = 1;
    base = DateTime.utc(2026, 12, 3, 10);
    now = base;
    seconds = 0;
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    sessions = FishingSessionRepository(
      db,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
      clock: () => now,
    );
    repo = FishingAutoCompletionRepository(
      db,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
      clock: () => now,
    );
    session = (await sessions.startOrResume(
      'guest',
      FishingStartInput(waterbodyId: key(1)),
    ))!.session.id;
    await cache(boundary());
    expect(await repo.startRun('guest', key(2)), isTrue);
  });
  tearDown(() async {
    repo.dispose();
    sessions.dispose();
    await db.close();
  });
  Future<FishingAutoObservation> fix({
    int step = 10,
    double lat = 0.03,
    double lon = 0.005,
    double accuracy = 5,
    DateTime? observed,
    bool mocked = false,
  }) async {
    seconds += step;
    now = base.add(Duration(seconds: seconds));
    return await repo.observe(
      'guest',
      session,
      runId: key(2),
      fix: AutoFishingFix(
        latitude: lat,
        longitude: lon,
        accuracyM: accuracy,
        observedAt: observed ?? now,
        receivedAt: now,
        isMocked: mocked,
      ),
      monotonicElapsed: Duration(seconds: seconds),
    );
  }

  test('source hash, revision and complete polygon reject tampering axis dateline degeneracy', () {
    final data = boundary();
    final parsed = WaterbodyAutoBoundary.fromJson(data, waterbodyId: key(1));
    expect(parsed.distanceMeters(0.005, 0.005), 0);
    expect(parsed.distanceMeters(0.03, 0.005), closeTo(2223.9, 1));
    expect(
      () => WaterbodyAutoBoundary.fromJson({
        ...data,
        'geometry_json': '{}',
      }, waterbodyId: key(1)),
      throwsFormatException,
    );
    expect(
      () => WaterbodyAutoBoundary.fromJson({
        ...data,
        'revision': '0' * 64,
      }, waterbodyId: key(1)),
      throwsFormatException,
    );
    expect(
      () => WaterbodyAutoBoundary.fromJson(
        boundary(
          coordinates: [
            [
              [
                [179, 0],
                [-179, 0],
                [-179, 1],
                [179, 0],
              ],
            ],
          ],
        ),
        waterbodyId: key(1),
      ),
      throwsFormatException,
    );
    expect(
      () => WaterbodyAutoBoundary.fromJson(
        boundary(
          coordinates: [
            [
              [
                [0, 0],
                [1, 0],
                [2, 0],
                [0, 0],
              ],
            ],
          ],
        ),
        waterbodyId: key(1),
      ),
      throwsFormatException,
    );
  });
  test('thresholds are approved lake reservoir river sea values and GPS error prevents false departure', () async {
    for (final kind in ['lake', 'reservoir', 'regulated_lake']) {
      expect(
        WaterbodyAutoBoundary.fromJson(
          boundary(kind: kind),
          waterbodyId: key(1),
        ).thresholdM,
        1000,
      );
    }
    expect(
      WaterbodyAutoBoundary.fromJson(
        boundary(kind: 'river'),
        waterbodyId: key(1),
      ).thresholdM,
      2000,
    );
    expect(
      WaterbodyAutoBoundary.fromJson(
        boundary(kind: 'sea'),
        waterbodyId: key(1),
      ).thresholdM,
      5000,
    );
    expect((await fix(accuracy: 2000)).status, FishingAutoStatus.inside);
    expect(await db.select(db.fishingAutoCandidates).get(), isEmpty);
  });
  test('continuous thirty monotonic minutes complete once with private evidence and unchanged initial snapshot', () async {
    final initial = (await sessions.watchById('guest', session).first)!
        .initialSnapshot
        .toJson();
    var result = await fix();
    expect(result.status, FishingAutoStatus.waiting);
    final candidate = result.candidateAt;
    for (var i = 0; i < 179; i++) {
      result = await fix();
      expect(result.status, FishingAutoStatus.waiting);
    }
    result = await fix();
    expect(result.status, FishingAutoStatus.completed);
    final completed = (await sessions.watchById('guest', session).first)!;
    expect(completed.endedAt, now);
    expect(completed.initialSnapshot.toJson(), initial);
    expect(result.evidence!.candidateAt, candidate);
    expect(await db.select(db.fishingCompletionEvidence).get(), hasLength(1));
    expect(await db.select(db.fishingAutoCandidates).get(), isEmpty);
    final payload =
        (await db.select(db.fishingCompletionEvidence).get()).single.payload;
    expect(payload, isNot(contains('latitude')));
    expect(payload, isNot(contains('longitude')));
    final summaries = FishingSummaryRepository(
      db,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
    );
    addTearDown(summaries.dispose);
    expect(
      (await summaries.read('guest', session))!.completionEvidence!.detectedAt,
      completed.endedAt,
    );
    expect((await fix()).status, FishingAutoStatus.unavailable);
    expect(await db.select(db.fishingCompletionEvidence).get(), hasLength(1));
  });
  test('gap return revision missing and OFF reset rather than crediting unobserved time', () async {
    final first = await fix();
    final gap = await fix(step: 1800);
    expect(gap.status, FishingAutoStatus.waiting);
    expect(gap.candidateAt, isNot(first.candidateAt));
    expect((await fix(lat: 0.005)).status, FishingAutoStatus.inside);
    expect(await db.select(db.fishingAutoCandidates).get(), isEmpty);
    await fix();
    await cache(boundary(kind: 'reservoir'));
    final revised = await fix();
    expect(revised.candidateAt, now);
    await db.delete(db.waterbodyCards).go();
    expect((await fix()).status, FishingAutoStatus.unavailable);
    await cache(boundary());
    await fix();
    expect(await repo.setEnabled('guest', false), isTrue);
    expect(await repo.watchEnabled('guest').first, isFalse);
    expect(await db.select(db.fishingAutoCandidates).get(), isEmpty);
    expect((await fix()).status, FishingAutoStatus.unavailable);
  });
  test('restart background explicit cancellation stale fixes and same owner ABA cannot resume candidate', () async {
    await fix();
    await repo.reset('guest', key(2));
    expect((await fix()).status, FishingAutoStatus.unavailable);
    expect(await repo.startRun('guest', key(2)), isTrue);
    final fresh = await fix();
    expect(fresh.candidateAt, now);
    final oldTime = now;
    expect(
      (await fix(observed: oldTime)).status,
      FishingAutoStatus.unavailable,
    );
    repo.dispose();
    repo = FishingAutoCompletionRepository(
      db,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
      clock: () => now,
    );
    expect((await fix()).status, FishingAutoStatus.unavailable);
    expect(await repo.startRun('guest', key(2)), isTrue);
    await fix();
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(key: 'session_generation', value: 'next'),
        );
    expect((await fix()).status, FishingAutoStatus.unavailable);
    expect(
      (await sessions.watchById('guest', session).first)!.status,
      'active',
    );
  });
  test('wall clock jumps cannot replace monotonic wait and future or old samples reset', () async {
    final first = await fix();
    now = now.add(const Duration(hours: 2));
    final jump = await repo.observe(
      'guest',
      session,
      runId: key(2),
      fix: AutoFishingFix(
        latitude: 0.03,
        longitude: 0.005,
        accuracyM: 5,
        observedAt: now,
        receivedAt: now,
      ),
      monotonicElapsed: const Duration(seconds: 20),
    );
    expect(jump.status, FishingAutoStatus.waiting);
    expect(jump.candidateAt, first.candidateAt);
    now = now.add(const Duration(seconds: 10));
    final stale = await repo.observe(
      'guest',
      session,
      runId: key(2),
      fix: AutoFishingFix(
        latitude: 0.03,
        longitude: 0.005,
        accuracyM: 5,
        observedAt: now.subtract(const Duration(seconds: 60)),
        receivedAt: now,
      ),
      monotonicElapsed: const Duration(seconds: 30),
    );
    expect(stale.status, FishingAutoStatus.unavailable);
  });
  test(
    'approved sixty-second freshness and silence boundaries are conservative',
    () async {
      for (final age in [59, 60]) {
        await repo.startRun('guest', key(2));
        now = base.add(const Duration(minutes: 2));
        final result = await repo.observe(
          'guest',
          session,
          runId: key(2),
          fix: AutoFishingFix(
            latitude: 0.03,
            longitude: 0.005,
            accuracyM: 5,
            observedAt: now.subtract(Duration(seconds: age)),
            receivedAt: now,
          ),
          monotonicElapsed: Duration.zero,
        );
        expect(
          result.status,
          age == 59 ? FishingAutoStatus.waiting : FishingAutoStatus.unavailable,
        );
      }
      await repo.startRun('guest', key(2));
      seconds = 120;
      final first = await fix(step: 1);
      final continuous = await fix(step: 59);
      expect(continuous.candidateAt, first.candidateAt);
      final restarted = await fix(step: 60);
      expect(restarted.status, FishingAutoStatus.waiting);
      expect(restarted.candidateAt, now);
      expect(restarted.candidateAt, isNot(first.candidateAt));
    },
  );
  test(
    'unknown zero accuracy never means a perfectly located departure',
    () async {
      await fix();
      expect((await fix(accuracy: 0)).status, FishingAutoStatus.unavailable);
      expect(await db.select(db.fishingAutoCandidates).get(), isEmpty);
      expect(
        (await sessions.watchById('guest', session).first)!.status,
        'active',
      );
    },
  );
  test(
    'mocked device positions reset an existing departure candidate',
    () async {
      await fix();
      expect((await fix(mocked: true)).status, FishingAutoStatus.unavailable);
      expect(await db.select(db.fishingAutoCandidates).get(), isEmpty);
      expect(
        (await sessions.watchById('guest', session).first)!.status,
        'active',
      );
    },
  );
  test('completion evidence rejects false verdicts private fields and forged provenance', () async {
    for (var i = 0; i < 181; i++) {
      await fix();
    }
    final evidence = (await repo.readEvidence('guest', session))!;
    for (final malformed in [
      {...evidence.data, 'distance_m': 1000},
      {...evidence.data, 'accuracy_m': 0},
      {...evidence.data, 'run_id': 'foreign'},
      {...evidence.data, 'version': 0},
      {...evidence.data, 'geometry_sha256': '0' * 64},
      {...evidence.data, 'latitude': 0.03},
    ]) {
      expect(
        () => FishingAutoCompletionEvidence(malformed),
        throwsFormatException,
      );
    }
  });
  test('manual and legacy geometry are unavailable before GPS and do not manufacture a boundary', () async {
    await (db.update(db.waterbodyCards)..where((r) => r.id.equals(key(1))))
        .write(const WaterbodyCardsCompanion(details: Value('{}')));
    expect(
      await repo.unavailableReason('guest', session),
      'boundary_unavailable',
    );
    expect((await fix()).status, FishingAutoStatus.unavailable);
    await sessions.complete('guest', session);
    expect(await repo.unavailableReason('guest', session), 'session_inactive');
    expect(await repo.readEvidence('guest', session), isNull);
  });
  test('pause synchronously cancels pending startup before generation read returns', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    writes.beforeGeneration = () async {
      entered.complete();
      await release.future;
    };
    final starting = repo.startRun('guest', key(3));
    await entered.future;
    await repo.reset('guest', key(3));
    release.complete();
    expect(await starting, isFalse);
    expect(
      (await repo.observe(
        'guest',
        session,
        runId: key(3),
        fix: AutoFishingFix(
          latitude: 0.03,
          longitude: 0.005,
          accuracyM: 5,
          observedAt: now,
          receivedAt: now,
        ),
        monotonicElapsed: Duration.zero,
      )).status,
      FishingAutoStatus.unavailable,
    );
  });
  test('completion cannot end before an already recorded child after clock rollback', () async {
    for (var i = 0; i < 180; i++) {
      await fix();
    }
    now = now.add(const Duration(minutes: 2));
    await sessions.recordBite('guest', session, eventId: key(5));
    expect((await fix()).status, FishingAutoStatus.unavailable);
    expect(
      (await sessions.watchById('guest', session).first)!.status,
      'active',
    );
    expect(await db.select(db.fishingCompletionEvidence).get(), isEmpty);
  });
  test(
    'lost session CAS never records successful completion evidence',
    () async {
      for (var i = 0; i < 180; i++) {
        await fix();
      }
      writes.rejectCompletionWrite = true;
      expect((await fix()).status, FishingAutoStatus.unavailable);
      expect(
        (await db.select(db.fishingSessions).get()).single.status,
        'active',
      );
      expect(await db.select(db.fishingCompletionEvidence).get(), isEmpty);
    },
  );
  test('fix expiry during final SQL awaits rolls back completion', () async {
    for (var i = 0; i < 180; i++) {
      await fix();
    }
    writes.onEvidence = () {
      now = now.add(const Duration(seconds: 60));
    };
    expect((await fix()).status, FishingAutoStatus.unavailable);
    expect((await db.select(db.fishingSessions).get()).single.status, 'active');
    expect(await db.select(db.fishingCompletionEvidence).get(), isEmpty);
  });
  for (final cancel in [true, false]) {
    test(
      'completion rollback when run reset or epoch changes after evidence SQL ($cancel)',
      () async {
        for (var i = 0; i < 180; i++) {
          await fix();
        }
        Future<void>? resetting;
        writes.onEvidence = () {
          if (cancel) {
            resetting = repo.reset('guest', key(2));
          } else {
            epoch++;
          }
        };
        final result = await fix();
        await resetting;
        expect(result.status, FishingAutoStatus.unavailable);
        expect(
          (await db.select(db.fishingSessions).get()).single.status,
          'active',
        );
        expect(await db.select(db.fishingCompletionEvidence).get(), isEmpty);
      },
    );
  }
  test(
    'guest transfer never overwrites an explicit account auto setting',
    () async {
      await repo.setEnabled('guest', false);
      final account = key(91);
      await db
          .into(db.fishingAutoPreferences)
          .insert(
            FishingAutoPreferencesCompanion.insert(
              ownerId: account,
              enabled: true,
              version: 7,
              updatedAt: now,
            ),
          );
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': account}),
            ),
          );
      await FishingSessionsGuestData(db).transferTo(account);
      final pref = (await db.select(db.fishingAutoPreferences).get()).single;
      expect(pref.ownerId, account);
      expect(pref.enabled, isTrue);
      expect(pref.version, 7);
    },
  );
  test(
    'outer HTTP kind source and id must match inner boundary receipt',
    () async {
      for (final field in ['kind', 'source', 'id']) {
        await cache(boundary());
        await repo.startRun('guest', key(2));
        await fix();
        final row = (await db.select(db.waterbodyCards).get()).single;
        final details = jsonDecode(row.details!) as Map<String, Object?>;
        details[field] = switch (field) {
          'kind' => 'river',
          'id' => key(99),
          _ => {'id': 'foreign', 'record': 'synthetic-1'},
        };
        await (db.update(
          db.waterbodyCards,
        )..where((r) => r.id.equals(key(1)))).write(
          WaterbodyCardsCompanion(details: Value(jsonEncode(details))),
        );
        expect(
          await repo.unavailableReason('guest', session),
          'boundary_unavailable',
        );
        expect((await fix()).status, FishingAutoStatus.unavailable);
        expect(await db.select(db.fishingAutoCandidates).get(), isEmpty);
      }
    },
  );
  test('guest preference and completion evidence transfer while transient candidate never resumes', () async {
    await repo.setEnabled('guest', false);
    await repo.setEnabled('guest', true);
    await repo.startRun('guest', key(2));
    await fix();
    for (var i = 0; i < 180; i++) {
      await fix();
    }
    final account = key(90);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': account}),
          ),
        );
    await FishingSessionsGuestData(db).transferTo(account);
    owner = account;
    epoch++;
    expect(await repo.readEvidence(account, session), isNotNull);
    expect(await db.select(db.fishingAutoCandidates).get(), isEmpty);
    expect(
      (await db.select(db.fishingAutoPreferences).get()).single.ownerId,
      account,
    );
    await db.clearAll();
    expect(await repo.readEvidence(account, session), isNull);
    expect(await db.select(db.fishingCompletionEvidence).get(), hasLength(1));
  });
}
