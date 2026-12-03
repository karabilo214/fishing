import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/fish_recognition/domain/fish_recognition.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recognition_fixture.dart';

void main() {
  late RecognitionFixture fixture;
  setUp(() async {
    fixture = RecognitionFixture();
    await fixture.prepare();
  });
  tearDown(() async => await fixture.close());
  test(
    'explicit POST persists key and free GET saves validated SQLite result',
    () async {
      final id = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
      expect(fixture.postedKeys, [id]);
      expect(
        (await fixture.recognition.read(recognitionOwner, id))!.operationId,
        recognitionOperation,
      );
      expect(await fixture.db.select(fixture.db.tackleItems).get(), isEmpty);
      await fixture.recognition.poll(recognitionOwner, id);
      final saved = (await fixture.recognition.read(recognitionOwner, id))!;
      expect(saved.answer!.raw['identification'], isNotNull);
      await fixture.recognition.poll(recognitionOwner, id);
      expect(fixture.gets, 1);
      expect(fixture.postedKeys, hasLength(1));
      expect(await fixture.db.select(fixture.db.tackleItems).get(), isEmpty);
    },
  );
  test(
    'uncertain POST requires explicit recovery with the stable key',
    () async {
      fixture.uncertain = true;
      final id = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
      expect(
        (await fixture.recognition.read(recognitionOwner, id))!.phase,
        'uncertain',
      );
      await fixture.recognition.refreshPending();
      expect(fixture.postedKeys, [id]);
      // The second attempt represents a newly available connection.
      fixture.uncertain = false;
      await fixture.recognition.submit(recognitionOwner, id);
      expect(fixture.postedKeys, [id, id]);
    },
  );
  test('owner logout and same-account reentry discard old response', () async {
    fixture
      ..postWait = Completer<void>()
      ..postEntered = Completer<void>();
    final sending = fixture.recognition.start(fixture.mediaId, 'en');
    await fixture.postEntered!.future;
    fixture.access = const MediaOwnerContext(
      ownerId: recognitionOwner,
      cloudAllowed: true,
      sessionEpoch: 2,
    );
    fixture.recognition.invalidate();
    fixture.postWait!.complete();
    await sending;
    final rows = await fixture.db.select(fixture.db.fishRecognitions).get();
    final payload = jsonDecode(rows.single.payload) as Map<String, Object?>;
    expect(payload['operation_id'], isNull);
    expect(payload['result'], isNull);
  });
  test('guest cannot create paid request', () async {
    fixture.access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 2,
    );
    expect(await fixture.recognition.start(fixture.mediaId, 'en'), isNull);
    expect(fixture.postedKeys, isEmpty);
  });
  test('deleted source persists honest failure without a poll', () async {
    final id = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
    await fixture.media.applyRemoteMetadata(
      recognitionOwner,
      fixture.mediaId,
      '2',
      null,
    );
    await fixture.recognition.poll(recognitionOwner, id);
    final saved = (await fixture.recognition.read(recognitionOwner, id))!;
    expect(saved.errorCode, 'recognition_source_unavailable');
    expect(saved.phase, 'failed');
    expect(fixture.gets, 0);
  });
  test(
    'foreign hash and forbidden proposed fields never become ready proposals',
    () async {
      fixture.wrongSource = true;
      final id = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
      await fixture.recognition.poll(recognitionOwner, id);
      final invalid = (await fixture.recognition.read(recognitionOwner, id))!;
      expect(invalid.answer, isNull);
      expect(invalid.phase, 'failed');
      expect(invalid.errorCode, 'response_invalid');
      expect(invalid.operationId, recognitionOperation);
      await fixture.recognition.refreshPending();
      expect(fixture.gets, 1);
      final result = fixture.result();
      result['source_sha256'] = fixture.sourceSha;
      final raw = result['recognition']! as Map<String, Object?>;
      raw['proposed_fields'] = {'quantity': 10};
      expect(
        () => FishRecognitionAnswer.fromJson(
          result,
          mediaId: fixture.mediaId,
          sourceSha256: fixture.sourceSha,
        ),
        throwsFormatException,
      );
    },
  );
  test('disabled provider produces no phantom result', () async {
    fixture.disabled = true;
    final id = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
    final saved = (await fixture.recognition.read(recognitionOwner, id))!;
    expect(saved.answer, isNull);
    expect(saved.errorCode, 'ai_provider_unavailable');
    expect(saved.phase, 'failed');
  });
  test(
    'malformed persisted operation identity cannot become a network path',
    () async {
      final id = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
      final saved = (await fixture.recognition.read(recognitionOwner, id))!;
      final payload = Map<String, Object?>.of(saved.toJson())
        ..['operation_id'] = '../foreign';
      expect(
        () => SavedFishRecognition.fromJson(id, recognitionOwner, payload),
        throwsFormatException,
      );
    },
  );
  test(
    'optional reference changes intent and remains stable during recovery',
    () async {
      fixture.uncertain = true;
      final first = (await fixture.recognition.start(
        fixture.mediaId,
        'en',
        reference: const FishReference('ruler', 0.3),
      ))!;
      await fixture.recognition.refreshPending();
      expect(fixture.postedKeys, [first]);
      final again = (await fixture.recognition.start(
        fixture.mediaId,
        'en',
        reference: const FishReference('ruler', 0.3),
      ))!;
      expect(again, first);
      final next = (await fixture.recognition.start(
        fixture.mediaId,
        'en',
        reference: const FishReference('ruler', 0.4),
      ))!;
      expect(next, isNot(first));
    },
  );
  test('coordinator free recovery never posts unknown intents', () async {
    fixture.uncertain = true;
    await fixture.recognition.start(fixture.mediaId, 'en');
    final coordinator = FishRecognitionCoordinator(
      () => fixture.recognition,
      enabled: true,
    );
    await coordinator.resume();
    expect(fixture.postedKeys, hasLength(1));
    expect(fixture.gets, 0);
    var constructed = false;
    await FishRecognitionCoordinator(() {
      constructed = true;
      return fixture.recognition;
    }, enabled: false).resume();
    expect(constructed, isFalse);
  });
  test('ranges reject exact values and source mismatch', () {
    final value = fixture.result();
    final raw = value['recognition']! as Map<String, Object?>;
    (raw['length']! as Map<String, Object?>)['upper_m'] = 0.2;
    expect(
      () => FishRecognitionAnswer.fromJson(
        value,
        mediaId: fixture.mediaId,
        sourceSha256: fixture.sourceSha,
      ),
      throwsFormatException,
    );
  });
  test(
    'review CAS refuses concurrent replacement and logout does not resurrect',
    () async {
      final id = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
      await fixture.recognition.poll(recognitionOwner, id);
      final saved = (await fixture.recognition.read(recognitionOwner, id))!;
      final review = {
        'scientific_name': 'Esox lucius',
        'actual_length_m': 0.3,
        'actual_weight_kg': null,
      };
      expect(
        await fixture.recognition.confirmReview(
          saved,
          review,
          jsonEncode(saved.toJson()),
        ),
        isTrue,
      );
      expect(
        await fixture.recognition.confirmReview(saved, {
          ...review,
          'actual_length_m': 0.4,
        }, jsonEncode(saved.toJson())),
        isFalse,
      );
      expect(
        (await fixture.recognition
            .watchReview(recognitionOwner, id)
            .first)!['actual_length_m'],
        0.3,
      );
      fixture.access = const MediaOwnerContext(
        ownerId: recognitionOwner,
        cloudAllowed: true,
        sessionEpoch: 2,
      );
      fixture.recognition.invalidate();
      await fixture.db.clearAll();
      expect(
        await fixture.recognition.confirmReview(
          saved,
          review,
          jsonEncode(saved.toJson()),
        ),
        isFalse,
      );
    },
  );
  test(
    'malformed ready timestamp is terminal instead of endless GET',
    () async {
      fixture.transform = (data) => {...data, 'checked_at': 123};
      final id = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
      await fixture.recognition.poll(recognitionOwner, id);
      final saved = (await fixture.recognition.read(recognitionOwner, id))!;
      expect(saved.phase, 'failed');
      expect(saved.errorCode, 'response_invalid');
      await fixture.recognition.refreshPending();
      expect(fixture.gets, 1);
    },
  );
}
