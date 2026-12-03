import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/catches/presentation/catch_detail_editor.dart';
import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_screen.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../fish_recognition/recognition_fixture.dart';
import '../fishing_sessions/fishing_session_screen_test.dart'
    show tapFishing, unmountFishing;
import 'catch_detail_screen_test.dart' show revealCatch;

class CancelCatchCamera extends ImagePicker {
  new({this.fail = false});
  final bool fail;
  int calls = 0;
  ImageSource? receivedSource;
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    receivedSource = source;
    calls++;
    if (fail) throw StateError('Synthetic camera unavailable');
    return null;
  }
}

void catchMediaWidgetTests() {
  group('Private catch media', () {
    late RecognitionFixture fixture;
    late FishingSessionRepository sessions;
    late CatchRepository catches;
    late String sessionId;
    late CancelCatchCamera picker;
    late MediaRepository cameraMedia;
    setUp(() async {
      fixture = RecognitionFixture();
      await fixture.prepare();
      sessions = FishingSessionRepository(
        fixture.db,
        isOwner: (owner) => owner == fixture.access.ownerId,
        epoch: () => fixture.access.sessionEpoch,
      );
      catches = CatchRepository(
        fixture.db,
        sessions: sessions,
        isOwner: (owner) => owner == fixture.access.ownerId,
        epoch: () => fixture.access.sessionEpoch,
        recognitions: () => fixture.recognition,
        validateNewCatchPhotos: (owner, ids) async => [
          for (final id in ids)
            CatchPhotoBinding(
              mediaId: id,
              localProcessedSha256: fixture.sourceSha,
              canonicalSourceSha256: fixture.sourceSha,
            ),
        ],
      );
      sessionId = (await sessions.startOrResume(
        recognitionOwner,
        FishingStartInput(placeName: 'Synthetic media catch shore'),
      ))!.session.id;
    });
    tearDown(() async {
      catches.dispose();
      sessions.dispose();
      cameraMedia.dispose();
      await fixture.close();
    });

    Future<ProviderContainer> mount(
      WidgetTester tester, {
      String? id,
      bool screen = false,
      bool failCamera = false,
    }) async {
      picker = CancelCatchCamera(fail: failCamera);
      cameraMedia = MediaRepository(
        vault: fixture.vault,
        api: fixture.media.api,
        context: () => fixture.access,
        files: fixture.media.files,
        processor: fixture.media.processor,
        picker: picker,
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(fixture.db),
          mediaVaultProvider.overrideWithValue(fixture.vault),
          mediaRepositoryProvider.overrideWithValue(cameraMedia),
          mediaOwnerContextProvider.overrideWithValue(fixture.access),
          fishRecognitionRepositoryProvider.overrideWithValue(
            fixture.recognition,
          ),
          fishingSessionRepositoryProvider.overrideWithValue(sessions),
          catchRepositoryProvider.overrideWithValue(catches),
          displayUnitsProvider.overrideWithValue(
            const AsyncData(DisplayUnits()),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: screen
                ? const FishingScreen()
                : CatchDetailEditor(
                    owner: recognitionOwner,
                    sessionId: sessionId,
                    eventId: id,
                  ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    for (final fail in [false, true]) {
      testWidgets('camera ${fail ? 'error' : 'cancel'} keeps '
          'the already saved single catch mark', (tester) async {
        final container = await mount(tester, screen: true, failCamera: fail);
        await tapFishing(
          tester,
          find.byKey(const ValueKey('fishing-event-catch')),
        );
        expect(picker.calls, 0);
        final before = await tester.runAsync(
          () => sessions.watchActivity(recognitionOwner, sessionId).first,
        );
        expect(before!.events, hasLength(1));
        final eventId = before.events.single.id;
        await tapFishing(
          tester,
          find.byKey(const ValueKey('catch-offer-camera')),
        );
        await tester.runAsync(() async {
          for (var attempt = 0; picker.calls == 0 && attempt < 50; attempt++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        });
        await tester.pumpAndSettle();
        expect(picker.calls, 1);
        expect(picker.receivedSource, ImageSource.camera);
        expect(find.text('Catch details'), findsOneWidget);
        await revealCatch(tester, find.byKey(const ValueKey('catch-save')));
        final after = await tester.runAsync(
          () => sessions.watchActivity(recognitionOwner, sessionId).first,
        );
        expect(after!.events.single.id, eventId);
        expect(after.catchMarks, 1);
        expect(after.biteMarks, 1);
        final detail = await tester.runAsync(
          () => catches.read(recognitionOwner, eventId),
        );
        expect(detail!.input.photoIds, isEmpty);
        expect(fixture.postedKeys, isEmpty);
        expect(fixture.gets, 0);
        await unmountFishing(tester, container);
      });
    }

    testWidgets('attaching a ready local AI result preserves ranges '
        'without copying actuals or calling HTTP', (tester) async {
      final recognitionId = (await tester.runAsync(() async {
        final recognitionId = (await fixture.recognition.start(
          fixture.mediaId,
          'en',
        ))!;
        await fixture.recognition.poll(recognitionOwner, recognitionId);
        final ready = (await fixture.recognition.read(
          recognitionOwner,
          recognitionId,
        ))!;
        expect(
          await fixture.recognition.confirmReview(ready, {
            'scientific_name': 'Esox lucius',
            'confirmed_at': DateTime.now().toUtc().toIso8601String(),
            'actual_length_m': 0.3,
            'actual_weight_kg': null,
          }, jsonEncode(ready.toJson())),
          isTrue,
        );
        return recognitionId;
      }))!;
      fixture.postedKeys.clear();
      fixture.gets = 0;
      final id = const Uuid().v4();
      await sessions.recordCatch(recognitionOwner, sessionId, eventId: id);
      final container = await mount(tester, id: id);
      await revealCatch(tester, find.text('Choose a saved result'));
      await tapFishing(tester, find.text('Esox lucius'));
      expect(find.text('AI estimated length range'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Attach this saved result'),
      );
      await tester.pumpAndSettle();
      await revealCatch(tester, find.byKey(const ValueKey('catch-save')));
      final detail = await tester.runAsync(
        () => catches.read(recognitionOwner, id),
      );
      expect(detail!.aiSnapshot!.recognitionId, recognitionId);
      expect(detail.aiSnapshot!.lengthRange!['lower_m'], 0.2);
      expect(detail.aiSnapshot!.sourceSha256, fixture.sourceSha);
      expect(detail.input.individuals, isEmpty);
      expect(detail.input.groupTotalWeightKg, isNull);
      expect(detail.input.species, isNull);
      expect(fixture.postedKeys, isEmpty);
      expect(fixture.gets, 0);
      await unmountFishing(tester, container);
    });
  });
}

void main() => catchMediaWidgetTests();
