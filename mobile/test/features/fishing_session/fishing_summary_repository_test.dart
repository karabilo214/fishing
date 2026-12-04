// Descriptions distinguish recording completeness from actual fish totals.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_summary_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_summary.dart';
import 'package:flutter_test/flutter_test.dart';

String key(int n) => '10000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
void main() {
  late AppDatabase db;
  late FishingSessionRepository sessions;
  late CatchRepository catches;
  late FishingSummaryRepository summaries;
  late DateTime now;
  late String? owner;
  late int epoch;
  late String session;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 3, 10);
    owner = 'guest';
    epoch = 1;
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    sessions = FishingSessionRepository(
      db,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
      clock: () => now,
    );
    catches = CatchRepository(
      db,
      sessions: sessions,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
      validateNewCatchPhotos: (o, ids) async => [
        for (final id in ids)
          CatchPhotoBinding(mediaId: id, localProcessedSha256: 'a' * 64),
      ],
    );
    summaries = FishingSummaryRepository(
      db,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
    );
    session = (await sessions.startOrResume(
      'guest',
      FishingStartInput(placeName: 'Private synthetic place'),
    ))!.session.id;
  });
  tearDown(() async {
    summaries.dispose();
    catches.dispose();
    sessions.dispose();
    await db.close();
  });
  Future<void> complete() async {
    now = now.add(const Duration(hours: 1));
    await sessions.complete('guest', session);
  }

  test(
    'negative experience follows local catch photos and late corrections',
    () async {
      await complete();
      expect(
        (await summaries.read('guest', session))!.negativeExperience,
        isTrue,
      );
      await catches.save(
        'guest',
        session,
        key(81),
        input: CatchDetailsInput(quantity: 3),
        baseVersion: null,
        createEvent: true,
      );
      final withoutPhoto = (await summaries.read('guest', session))!;
      expect(withoutPhoto.negativeExperience, isTrue);
      expect(withoutPhoto.knownQuantitySum, 3);
      await catches.save(
        'guest',
        session,
        key(81),
        input: CatchDetailsInput(quantity: 3, photoIds: [key(82)]),
        baseVersion: 1,
      );
      final withLocalPhoto = (await summaries.read('guest', session))!;
      expect(withLocalPhoto.negativeExperience, isFalse);
      expect(withLocalPhoto.knownQuantitySum, 3);
      await catches.delete('guest', session, key(81), baseVersion: 2);
      expect(
        (await summaries.read('guest', session))!.negativeExperience,
        isTrue,
      );
    },
  );

  test(
    'invalid completion evidence does not hide factual completed history',
    () async {
      await sessions.recordCatch('guest', session, eventId: key(77));
      await complete();
      await db
          .into(db.fishingCompletionEvidence)
          .insert(
            FishingCompletionEvidenceCompanion.insert(
              ownerId: 'guest',
              sessionId: session,
              payload: '{"invalid":true}',
            ),
          );
      final summary = await summaries.read('guest', session);
      expect(summary, isNotNull);
      expect(summary!.catchMarks, 1);
      expect(summary.biteMarks, 1);
      expect(summary.durationSeconds, 3600);
      expect(summary.completionEvidence, isNull);
      expect(summary.completionEvidenceUnavailable, isTrue);
      expect(summary.completeness, FishingSummaryCompleteness.unknown);
    },
  );
  test('active has no summary; empty completed has unknown completeness not verified zero fish', () async {
    expect(await summaries.read('guest', session), isNull);
    await complete();
    final summary = (await summaries.read('guest', session))!;
    expect(summary.durationSeconds, 3600);
    expect(summary.completeness, FishingSummaryCompleteness.unknown);
    expect(summary.catchMarks, 0);
    expect(summary.knownQuantitySum, 0);
    expect(summary.explicitOutcomes, isNull);
    expect(summary.records, isEmpty);
    expect(
      summary.session.initialSnapshot.toJson(),
      (await sessions.watchById('guest', session).first)!.initialSnapshot
          .toJson(),
    );
  });
  test(
    'marks, unknown quantities and explicit partial outcomes stay separate',
    () async {
      await sessions.recordBite('guest', session, eventId: key(1));
      await sessions.recordCatch('guest', session, eventId: key(2));
      await catches.save(
        'guest',
        session,
        key(3),
        input: CatchDetailsInput(quantity: 3),
        baseVersion: null,
        createEvent: true,
      );
      await catches.save(
        'guest',
        session,
        key(4),
        input: CatchDetailsInput(
          outcomes: CatchOutcomes(retained: 1, released: 2, unknown: 0),
        ),
        baseVersion: null,
        createEvent: true,
      );
      await sessions.recordBaitChange('guest', session, eventId: key(5));
      await sessions.changePoint(
        'guest',
        session,
        eventId: key(6),
        point: null,
      );
      await complete();
      final summary = (await summaries.read('guest', session))!;
      expect(summary.directBiteMarks, 1);
      expect(summary.biteMarks, 4);
      expect(summary.catchMarks, 3);
      expect(summary.knownQuantitySum, 3);
      expect(summary.unknownQuantityCatchCount, 2);
      expect(summary.missingOutcomesCatchCount, 2);
      expect(summary.explicitOutcomes!.retained, 1);
      expect(summary.explicitOutcomes!.released, 2);
      expect(summary.baitChangeMarks, 1);
      expect(summary.pointChangeMarks, 1);
    },
  );
  test('late changes and deleted catch update mounted stream without changing initial snapshot', () async {
    await sessions.recordCatch('guest', session, eventId: key(1));
    await complete();
    final updates = <FishingSessionSummary?>[];
    final sub = summaries.watch('guest', session).listen(updates.add);
    addTearDown(sub.cancel);
    Future<void> settle(bool Function() ready) async {
      for (var n = 0; n < 100 && !ready(); n++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(ready(), isTrue);
    }

    await settle(() => updates.isNotEmpty);
    final original = updates.last!.session.initialSnapshot.toJson();
    await catches.save(
      'guest',
      session,
      key(2),
      input: CatchDetailsInput(quantity: 4),
      baseVersion: null,
      createEvent: true,
    );
    await settle(() => updates.last?.catchMarks == 2);
    expect(updates.last!.lateCatchMarks, 1);
    await catches.save(
      'guest',
      session,
      key(2),
      input: CatchDetailsInput(quantity: 5),
      baseVersion: 1,
    );
    await settle(() => updates.last?.knownQuantitySum == 5);
    expect(updates.last!.records.last.detailVersion, 2);
    await catches.delete('guest', session, key(2), baseVersion: 2);
    await settle(() => updates.last?.catchMarks == 1);
    expect(updates.last!.unknownQuantityCatchCount, 1);
    expect(updates.last!.session.initialSnapshot.toJson(), original);
  });
  test(
    'group mass individual actuals and AI range never sum into each other',
    () async {
      await catches.save(
        'guest',
        session,
        key(1),
        input: CatchDetailsInput(
          groupTotalWeightKg: 9,
          individuals: [
            CatchIndividualActual(
              id: key(10),
              actualWeightKg: 2,
              actualLengthM: 0.3,
            ),
          ],
          photoIds: [key(20)],
        ),
        baseVersion: null,
        createEvent: true,
      );
      final row = (await db.select(db.catchDetails).get()).single;
      final payload = jsonDecode(row.payload) as Map<String, Object?>;
      payload['ai_snapshot'] = {
        'schema_version': 'catch-ai-snapshot/v1',
        'recognition_id': key(30),
        'media_id': key(20),
        'source_sha256': 'b' * 64,
        'recognition_sha256': 'c' * 64,
        'review_sha256': 'd' * 64,
        'task_version': 'typed/test',
        'checked_at': now.toIso8601String(),
        'confirmed_at': now.toIso8601String(),
        'length': {
          'lower_m': 0.4,
          'upper_m': 0.6,
          'confidence': null,
          'reason': 'Tentative',
        },
        'weight': null,
      };
      await (db.update(db.catchDetails)..where((r) => r.eventId.equals(key(1))))
          .write(CatchDetailsCompanion(payload: Value(jsonEncode(payload))));
      await complete();
      final summary = (await summaries.read('guest', session))!;
      expect(summary.groupWeights.single.weightKg, 9);
      expect(summary.individualActuals.single.actual.actualWeightKg, 2);
      expect(summary.aiSnapshots.single.snapshot.lengthRange!['lower_m'], 0.4);
      expect(summary.unknownQuantityCatchCount, 1);
      expect(summary.photoIds, [key(20)]);
      expect(summary.events.clear, throwsUnsupportedError);
      expect(
        () => summary.aiSnapshots.single.snapshot.data['weight'] = null,
        throwsUnsupportedError,
      );
    },
  );
  test(
    'missing photo does not erase facts and detail tombstones are excluded',
    () async {
      await catches.save(
        'guest',
        session,
        key(1),
        input: CatchDetailsInput(quantity: 2, photoIds: [key(20)]),
        baseVersion: null,
        createEvent: true,
      );
      await sessions.cancelEvent('guest', session, key(1), baseVersion: 1);
      await catches.save(
        'guest',
        session,
        key(2),
        input: CatchDetailsInput(quantity: 3, photoIds: [key(21)]),
        baseVersion: null,
        createEvent: true,
      );
      await complete();
      final summary = (await summaries.read('guest', session))!;
      expect(summary.catchMarks, 1);
      expect(summary.knownQuantitySum, 3);
      expect(summary.photoIds, [key(21)]);
      expect(summary.records.single.eventId, key(2));
    },
  );
  test('persistent expiration owner switch and same-account generation ABA hide old stream', () async {
    await complete();
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(key: 'session_generation', value: 'first'),
        );
    final updates = <FishingSessionSummary?>[];
    final sub = summaries.watch('guest', session).listen(updates.add);
    addTearDown(sub.cancel);
    Future<void> pump() =>
        Future<void>.delayed(const Duration(milliseconds: 20));
    await pump();
    expect(updates.last, isNotNull);
    await db.clearAll();
    await pump();
    expect(updates.last, isNull);
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(key: 'session_generation', value: 'second'),
        );
    await pump();
    expect(updates.last, isNull);
    expect(await summaries.read('guest', session), isNotNull);
    owner = key(99);
    epoch++;
    expect(await summaries.read('guest', session), isNull);
    owner = 'guest';
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'session_ending', value: '1'));
    expect(await summaries.read('guest', session), isNull);
  });
  test('account retained summary is hidden at logout and from B; only new A context restores access', () async {
    await complete();
    final accountA = key(90);
    final accountB = key(91);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': accountA}),
          ),
        );
    await FishingSessionsGuestData(db).transferTo(accountA);
    owner = accountA;
    epoch++;
    expect(await summaries.read(accountA, session), isNotNull);
    await db.clearAll();
    expect(await summaries.read(accountA, session), isNull);
    owner = accountB;
    epoch++;
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': accountB}),
          ),
        );
    expect(await summaries.read(accountA, session), isNull);
    expect(await summaries.read(accountB, session), isNull);
    owner = accountA;
    epoch++;
    await (db.update(db.syncState)..where((r) => r.key.equals('account')))
        .write(SyncStateCompanion(value: Value(jsonEncode({'id': accountA}))));
    expect(await summaries.read(accountA, session), isNotNull);
  });
  test('corrupt owner/version binding fails closed rather than publishing partial counts', () async {
    await sessions.recordCatch('guest', session, eventId: key(1));
    await complete();
    final row = (await db.select(db.fishingEvents).get()).single;
    final payload = jsonDecode(row.payload) as Map<String, Object?>;
    payload['owner_id'] = key(99);
    await (db.update(db.fishingEvents)..where((r) => r.id.equals(key(1))))
        .write(FishingEventsCompanion(payload: Value(jsonEncode(payload))));
    expect(await summaries.read('guest', session), isNull);
  });
}
