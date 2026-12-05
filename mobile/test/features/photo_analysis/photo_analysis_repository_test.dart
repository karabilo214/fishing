import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/photo_analysis/data/photo_analysis_repository.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

import 'photo_analysis_fixture.dart';

void main() => photoAnalysisRepositoryTests();

void photoAnalysisRepositoryTests() {
  late PhotoAnalysisFixture f;
  setUp(() async {
    f = PhotoAnalysisFixture();
    await f.prepare();
  });
  tearDown(() async => await f.close());
  for (final selection in ['zone_1', 'zone_2']) {
    test(
      'casting selection $selection is bound to the saved candidate list',
      () async {
        const casting = CastingPhotoInput(
          method: 'spinning',
          targetSpecies: 'Esox lucius',
          candidates: [
            CastingPhotoZone(
              polygon: [
                (x: .2, y: .3),
                (x: .4, y: .3),
                (x: .4, y: .6),
                (x: .2, y: .6),
              ],
              distanceMinM: 10,
              distanceMaxM: 20,
              depthMinM: 1,
              depthMaxM: 3,
              quality: 50,
              partialDepthCoverage: true,
            ),
          ],
        );
        f.transform = (result) => {
          ...result,
          'analysis': {
            ...result['analysis']! as Map<String, Object?>,
            'schema_version': 'ai-place-photo-analysis-output/v2',
            'selected_casting_candidate': selection,
          },
        };
        final id = (await f.analysis.start(
          f.photo,
          'en',
          casting: casting,
          waterbodyId: '69b9b93d-a75c-4c21-afd0-4a6f3a0b56c0',
        ))!;
        await f.analysis.poll(photoOwner, id);
        final saved = (await f.analysis.read(photoOwner, id))!;
        final request = f.postedBodies.single! as Map<String, Object?>;
        expect(request['casting'], casting.toJson());
        if (selection == 'zone_1') {
          expect(saved.answer?.selectedZone?.partialDepthCoverage, isTrue);
          expect(
            saved.answer?.selectedZone?.polygon,
            casting.candidates.single.polygon,
          );
        } else {
          expect(saved.phase, 'failed');
          expect(saved.errorCode, 'response_invalid');
          expect(saved.answer, isNull);
        }
        expect(f.postedKeys, [id]);
      },
    );
  }
  test(
    'explicit request binds photo and free GET persists observations offline',
    () async {
      final id = (await f.analysis.start(f.photo, 'en'))!;
      expect(f.postedKeys, [id]);
      await f.analysis.poll(photoOwner, id);
      final saved = (await f.analysis.read(photoOwner, id))!;
      expect(saved.answer!.findings.map((v) => v.kind), [
        'observation',
        'assumption',
      ]);
      expect(saved.answer!.findings.first.cells, ['A1', 'B1']);
      await f.analysis.poll(photoOwner, id);
      expect(f.gets, 1);
      f.analysis.dispose();
      final reopened = PhotoAnalysisRepository(
        f.db,
        ApiClient(f.dio),
        f.media,
        context: () => f.access,
      );
      expect(
        (await reopened.watchAll(photoOwner).first).single.answer!.findings,
        hasLength(2),
      );
      expect(f.postedKeys, [id]);
      reopened.dispose();
    },
  );
  test(
    'uncertain POST is never retried by poll; explicit recovery keeps key',
    () async {
      f.uncertain = true;
      final id = (await f.analysis.start(f.photo, 'en'))!;
      expect((await f.analysis.read(photoOwner, id))!.phase, 'uncertain');
      await f.analysis.poll(photoOwner, id);
      expect(f.postedKeys, [id]);
      expect(f.gets, 0);
      f.uncertain = false;
      await f.analysis.submit(photoOwner, id);
      expect(f.postedKeys, [id, id]);
      await f.analysis.poll(photoOwner, id);
      expect((await f.analysis.read(photoOwner, id))!.answer, isNotNull);
    },
  );
  test('guest and unverified account cannot create a paid request', () async {
    await f.db
        .into(f.db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': photoOwner, 'email_verified': false}),
          ),
        );
    expect(await f.analysis.start(f.photo, 'en'), isNull);
    f.access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 2,
    );
    expect(await f.analysis.start(f.photo, 'en'), isNull);
    expect(f.postedKeys, isEmpty);
  });
  test(
    'logout and same owner reentry cannot accept the old response',
    () async {
      f
        ..postEntered = Completer<void>()
        ..postWait = Completer<void>();
      final sending = f.analysis.start(f.photo, 'en');
      await f.postEntered!.future;
      f.access = const MediaOwnerContext(
        ownerId: photoOwner,
        cloudAllowed: true,
        sessionEpoch: 2,
      );
      f.analysis.invalidate();
      f.postWait!.complete();
      await sending;
      final row = (await f.db.select(f.db.photoAnalyses).get()).single;
      final payload = jsonDecode(row.payload) as Map<String, Object?>;
      expect(payload['operation_id'], isNull);
      expect(payload['result'], isNull);
    },
  );
  test(
    'changed photo link fails before free GET and never charges again',
    () async {
      final id = (await f.analysis.start(f.photo, 'en'))!;
      await (f.db.update(f.db.fishingPlacePhotos)
            ..where((r) => r.id.equals(f.photo.id)))
          .write(const FishingPlacePhotosCompanion(version: Value(2)));
      await f.analysis.poll(photoOwner, id);
      final saved = (await f.analysis.read(photoOwner, id))!;
      expect(saved.phase, 'failed');
      expect(saved.errorCode, 'recognition_source_unavailable');
      expect(f.gets, 0);
      expect(f.postedKeys, [id]);
    },
  );
  test('source removed during POST cannot become a saved response', () async {
    f
      ..postEntered = Completer<void>()
      ..postWait = Completer<void>();
    final sending = f.analysis.start(f.photo, 'en');
    await f.postEntered!.future;
    await (f.db.update(f.db.fishingPlacePhotos)
          ..where((r) => r.id.equals(f.photo.id)))
        .write(const FishingPlacePhotosCompanion(deleted: Value(true)));
    f.postWait!.complete();
    final id = (await sending)!;
    final saved = (await f.analysis.read(photoOwner, id))!;
    expect(saved.answer, isNull);
    expect(saved.phase, 'failed');
    expect(f.gets, 0);
  });
  test(
    'foreign source and invalid cells never become SQLite results',
    () async {
      f.wrongSource = true;
      final id = (await f.analysis.start(f.photo, 'en'))!;
      await f.analysis.poll(photoOwner, id);
      final saved = (await f.analysis.read(photoOwner, id))!;
      expect(saved.answer, isNull);
      expect(saved.phase, 'failed');
      expect(saved.errorCode, 'response_invalid');
      final result = f.result()..['source_sha256'] = f.sourceSha;
      final raw = result['analysis']! as Map<String, Object?>;
      ((raw['findings']! as List<Object?>).first!
          as Map<String, Object?>)['cells'] = [
        'D4',
      ];
      expect(
        () => PlacePhotoAnswer.fromJson(
          result,
          mediaId: f.mediaId,
          sourceSha256: f.sourceSha,
        ),
        throwsFormatException,
      );
    },
  );
  test('disabled provider has no phantom result or endless retry', () async {
    f.disabled = true;
    final id = (await f.analysis.start(f.photo, 'en'))!;
    final saved = (await f.analysis.read(photoOwner, id))!;
    expect(saved.phase, 'failed');
    expect(saved.answer, isNull);
    await f.analysis.poll(photoOwner, id);
    expect(f.postedKeys, [id]);
    expect(f.gets, 0);
  });
  test('malformed persisted operation identity cannot become URL', () async {
    final id = (await f.analysis.start(f.photo, 'en'))!;
    final saved = (await f.analysis.read(photoOwner, id))!;
    expect(
      () => SavedPlacePhotoAnalysis.fromJson(id, photoOwner, {
        ...saved.toJson(),
        'operation_id': '../foreign',
      }),
      throwsFormatException,
    );
  });
  test(
    'malformed answer is terminal with known operation and no endless GET',
    () async {
      f.transform = (data) => {...data, 'checked_at': 123};
      final id = (await f.analysis.start(f.photo, 'en'))!;
      await f.analysis.poll(photoOwner, id);
      expect((await f.analysis.read(photoOwner, id))!.phase, 'failed');
      await f.analysis.poll(photoOwner, id);
      expect(f.gets, 1);
    },
  );
  test('expired ready result stops polling after server rejection', () async {
    const id = '00000000-0000-4000-8000-000000000066';
    final saved = SavedPlacePhotoAnalysis(
      id: id,
      owner: photoOwner,
      mediaId: f.mediaId,
      sourceSha256: f.sourceSha,
      localSha256: f.photo.localProcessedSha256,
      language: 'en',
      phase: 'running',
      operationId: photoOperation,
      photoLinkId: f.photo.id,
      photoLinkVersion: f.photo.version,
      sessionId: f.photo.sessionId,
    );
    await f.db
        .into(f.db.photoAnalyses)
        .insert(
          PhotoAnalysesCompanion.insert(
            ownerId: photoOwner,
            id: id,
            payload: jsonEncode(saved.toJson()),
            updatedAt: DateTime.utc(2026, 12, 3),
          ),
        );
    f.invalidGet = true;
    await f.analysis.poll(photoOwner, id);
    final rejected = (await f.analysis.read(photoOwner, id))!;
    expect(rejected.phase, 'failed');
    expect(rejected.errorCode, 'ai_response_invalid');
    expect(rejected.answer, isNull);
    await f.analysis.poll(photoOwner, id);
    expect(f.gets, 1);
    expect(f.postedKeys, isEmpty);
  });

  final mutations = <String, void Function(Map<String, Object?>)>{
    'invented depth in a finding': (raw) {
      ((raw['findings']! as List<Object?>).first!
              as Map<String, Object?>)['depth_m'] =
          2;
    },
    'missing nullable confidence': (raw) {
      ((raw['findings']! as List<Object?>).first! as Map<String, Object?>)
          .remove('confidence');
    },
    'invented frame coordinates': (raw) {
      ((raw['findings']! as List<Object?>).first!
              as Map<String, Object?>)['latitude'] =
          12;
    },
    'non-null validity for this photo snapshot': (raw) {
      raw['valid_until'] = '2026-12-03T13:00:00Z';
    },
    'unavailable with retained findings': (raw) {
      raw['status'] = 'unavailable';
    },
    'complete with missing facts': (raw) {
      raw['data_quality'] = 'complete';
    },
    'ok with missing facts': (raw) {
      raw['status'] = 'ok';
    },
  };
  for (final entry in mutations.entries) {
    test('rejects ${entry.key}', () {
      final result = f.result();
      entry.value(result['analysis']! as Map<String, Object?>);
      expect(
        () => PlacePhotoAnswer.fromJson(
          result,
          mediaId: f.mediaId,
          sourceSha256: f.sourceSha,
        ),
        throwsFormatException,
      );
    });
  }
}
