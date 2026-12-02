import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/domain/tackle_recognition.dart';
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
      expect(saved.answer!.proposed!['name'], 'Proposed lure');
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
    final rows = await fixture.db.select(fixture.db.tackleRecognitions).get();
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
      (raw['proposed_fields']! as Map<String, Object?>)['quantity'] = 10;
      expect(
        () => TackleRecognitionAnswer.fromJson(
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
        () => SavedTackleRecognition.fromJson(id, recognitionOwner, payload),
        throwsFormatException,
      );
    },
  );
}
