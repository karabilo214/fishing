import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fish_recognition/recognition_fixture.dart';

void main() {
  late RecognitionFixture fixture;
  late FishingSessionRepository sessions;
  late CatchRepository catches;
  late String recognitionId;
  late String sessionId;
  const eventId = '10000000-0000-4000-8000-000000000001';
  setUp(() async {
    fixture = RecognitionFixture();
    await fixture.prepare();
    recognitionId = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
    await fixture.recognition.poll(recognitionOwner, recognitionId);
    await fixture.db
        .into(fixture.db.fishRecognitionReviews)
        .insert(
          FishRecognitionReviewsCompanion.insert(
            ownerId: recognitionOwner,
            id: recognitionId,
            payload: jsonEncode({
              'scientific_name': 'Esox lucius',
              'confirmed_at': '2026-12-03T10:00:00Z',
              'actual_length_m': 0.9,
              'actual_weight_kg': 3,
            }),
            updatedAt: DateTime.utc(2026, 12, 3),
          ),
        );
    sessions = FishingSessionRepository(
      fixture.db,
      isOwner: (o) => o == recognitionOwner,
      epoch: () => 1,
      clock: () => DateTime.utc(2026, 12, 3, 11),
    );
    sessionId = (await sessions.startOrResume(
      recognitionOwner,
      FishingStartInput(placeName: 'Synthetic'),
    ))!.session.id;
    catches = CatchRepository(
      fixture.db,
      sessions: sessions,
      isOwner: (o) => o == recognitionOwner,
      epoch: () => 1,
      recognitions: () => fixture.recognition,
      validateNewCatchPhotos: (o, ids) async => [
        for (final id in ids)
          CatchPhotoBinding(
            mediaId: id,
            localProcessedSha256: fixture.sourceSha,
            canonicalSourceSha256: fixture.sourceSha,
          ),
      ],
    );
  });
  tearDown(() async {
    catches.dispose();
    sessions.dispose();
    await fixture.close();
  });
  test(
    'explicit ready review snapshots estimate separately and never starts HTTP',
    () async {
      final beforePosts = fixture.postedKeys.length;
      final beforeGets = fixture.gets;
      final selection = await catches.prepareRecognition(
        recognitionOwner,
        recognitionId,
      );
      expect(selection, isNotNull);
      final result = await catches.save(
        recognitionOwner,
        sessionId,
        eventId,
        input: CatchDetailsInput(),
        baseVersion: null,
        createEvent: true,
        applyRecognition: selection!.ref,
      );
      expect(result.saved, isTrue);
      expect(result.details!.aiSnapshot!.lengthRange!['lower_m'], 0.2);
      expect(result.details!.input.individuals, isEmpty);
      expect(result.details!.input.groupTotalWeightKg, isNull);
      final link =
          (await fixture.db.select(fixture.db.catchPhotoLinks).get()).single;
      expect(link.scope, 'ai_source');
      expect(link.position, isNull);
      expect(fixture.postedKeys.length, beforePosts);
      expect(fixture.gets, beforeGets);
    },
  );
  test(
    'review CAS changed after selection cannot silently attach new review',
    () async {
      final selection = (await catches.prepareRecognition(
        recognitionOwner,
        recognitionId,
      ))!;
      await (fixture.db.update(
        fixture.db.fishRecognitionReviews,
      )..where((r) => r.id.equals(recognitionId))).write(
        FishRecognitionReviewsCompanion(
          payload: Value(
            jsonEncode({
              'scientific_name': 'Other tentative',
              'confirmed_at': '2026-12-03T10:00:00Z',
            }),
          ),
        ),
      );
      final result = await catches.save(
        recognitionOwner,
        sessionId,
        eventId,
        input: CatchDetailsInput(),
        baseVersion: null,
        createEvent: true,
        applyRecognition: selection.ref,
      );
      expect(result.status, CatchSaveStatus.conflict);
      expect(await fixture.db.select(fixture.db.fishingEvents).get(), isEmpty);
    },
  );
  test(
    'deleted canonical source rejects apply without creating a catch',
    () async {
      final selection = (await catches.prepareRecognition(
        recognitionOwner,
        recognitionId,
      ))!;
      await fixture.media.applyRemoteMetadata(
        recognitionOwner,
        fixture.mediaId,
        '2',
        null,
      );
      final result = await catches.save(
        recognitionOwner,
        sessionId,
        eventId,
        input: CatchDetailsInput(),
        baseVersion: null,
        createEvent: true,
        applyRecognition: selection.ref,
      );
      expect(result.status, CatchSaveStatus.referencesUnavailable);
      expect(await fixture.db.select(fixture.db.fishingEvents).get(), isEmpty);
    },
  );
}
