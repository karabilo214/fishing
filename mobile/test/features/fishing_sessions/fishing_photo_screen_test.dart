import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_camera_capture.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_place_photo_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_projected_depths.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_screen.dart';
import 'package:fishtactix/features/map/data/map_facts_providers.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/wait_for_widget.dart';
import '../media/media_fixture.dart';

class _CaptureRepository extends FishingPlacePhotoRepository {
  new(super.db, {required super.sessions})
    : super(
        media: () => throw StateError('No media access in this fixture.'),
        isOwner: (_) => true,
        epoch: () => 1,
        validatePhoto: (_, _) async => null,
      );

  late Future<FishingPlaceCaptureResult> Function() capture;
  int calls = 0;

  @override
  Future<FishingPlaceCaptureResult> captureAndStart(
    String owner, {
    Future<CameraMediaReceipt?> Function()? capture,
    FishingStartInput? input,
    Future<FishingCameraCapture?> Function()? nativeCapture,
  }) {
    calls++;
    return this.capture();
  }
}

void main() => fishingPhotoWidgetTests();

void fishingPhotoWidgetTests() {
  late AppDatabase db;
  late FishingSessionRepository sessions;
  late _CaptureRepository photos;
  late ProviderContainer container;
  var access = const MediaOwnerContext(
    ownerId: 'guest',
    cloudAllowed: false,
    sessionEpoch: 1,
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 1,
    );
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    sessions = FishingSessionRepository(
      db,
      isOwner: (owner) => owner == access.ownerId,
      epoch: () => access.sessionEpoch,
    );
    photos = _CaptureRepository(db, sessions: sessions);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tokenStoreProvider.overrideWithValue(MemoryTokenStore()),
        mediaOwnerContextProvider.overrideWith((_) => access),
        fishingOwnerProvider.overrideWith((ref) {
          return ref.watch(mediaOwnerContextProvider).ownerId;
        }),
        fishingSessionRepositoryProvider.overrideWithValue(sessions),
        fishingPlacePhotoRepositoryProvider.overrideWithValue(photos),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    photos.dispose();
    sessions.dispose();
    await db.close();
  });

  Future<void> mount(WidgetTester tester, {FishingStartInput? input}) async {
    if (const String.fromEnvironment('PHOTO_UI_PREVIEW').isNotEmpty) {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        for (final entry in {
          'Roboto': 'Roboto-Regular.ttf',
          'MaterialIcons': 'MaterialIcons-Regular.otf',
        }.entries) {
          final loader = FontLoader(entry.key)
            ..addFont(
              File(
                '../flutter/bin/cache/artifacts/material_fonts/${entry.value}',
              ).readAsBytes().then((bytes) => bytes.buffer.asByteData()),
            );
          await loader.load();
        }
      });
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: RepaintBoundary(
            key: const ValueKey('synthetic-preview'),
            child: FishingPhotoScreen(initialInput: input),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test(
    'keeps imported photo alignment with the local image identity',
    () async {
      final started = await sessions.startOrResume(
        'guest',
        FishingStartInput(placeName: 'Synthetic place'),
      );
      final photo = FishingPlacePhoto(
        ownerId: 'guest',
        id: '10000000-0000-4000-8000-000000000001',
        sessionId: started!.session.id,
        mediaId: '10000000-0000-4000-8000-000000000002',
        version: 1,
        localProcessedSha256: 'a' * 64,
        linkedAt: DateTime.utc(2026, 12, 3),
        source: 'gallery',
      );
      await db
          .into(db.fishingPlacePhotos)
          .insert(
            FishingPlacePhotosCompanion.insert(
              ownerId: photo.ownerId,
              id: photo.id,
              sessionId: photo.sessionId,
              mediaId: photo.mediaId,
              version: photo.version,
              deleted: false,
              payload: jsonEncode(photo.toJson()),
            ),
          );
      final alignment = FishingPhotoAlignment(
        point: const GridPoint(10.123456, 20.456789),
        heading: 270,
        tilt: 8,
        fieldOfView: 60,
        height: 1.8,
      );
      expect(await photos.saveAlignment(photo, alignment), isTrue);
      Future<FishingPhotoCalibration?> load(String hash) async {
        final provider = fishingPhotoCalibrationProvider((
          owner: photo.ownerId,
          photoId: photo.id,
          photoSha256: hash,
        ));
        final subscription = container.listen(provider, (_, _) {});
        try {
          return await container.read(provider.future);
        } finally {
          subscription.close();
        }
      }

      final saved = await load(photo.localProcessedSha256);
      expect(saved?.alignment?.toJson(), alignment.toJson());
      expect(saved?.camera, isNull);
      expect(await load('b' * 64), isNull);
    },
  );

  testWidgets(
    'selected forecast survives tab reopen for an existing unbound session',
    (tester) async {
      const bodyId = '10000000-0000-4000-8000-000000000010';
      final active = (await sessions.startOrResume(
        'guest',
        FishingStartInput(placeName: 'Original private place'),
      ))!.session;
      await db
          .into(db.waterbodyFishSnapshots)
          .insert(
            WaterbodyFishSnapshotsCompanion.insert(
              waterbodyId: bodyId,
              fetchedAt: DateTime.now().toUtc(),
              payload: jsonEncode({
                'status': 'available',
                'waterbody_id': bodyId,
                'species': [
                  for (final name in [
                    'Esox lucius',
                    'Perca fluviatilis',
                    'Rutilus rutilus',
                    'Abramis brama',
                    'Tinca tinca',
                  ])
                    {'scientific_name': name},
                ],
              }),
            ),
          );
      final selected = FishingStartInput(
        waterbodyId: bodyId,
        point: GridPoint.rounded(61.2, 24.2),
      );
      Future<FishingForecastContext?> current() => container
          .read(fishingSpeciesSuggestionsRepositoryProvider)
          .watchContext('guest', active.id)
          .first;
      await mount(tester, input: selected);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      expect((await tester.runAsync(current))!.waterbodyId, bodyId);
      final suggestions = find.byKey(
        const ValueKey('fishing-suggested-species'),
      );
      final pike = find.byKey(const ValueKey('fishing-suggested-Esox lucius'));
      await tester.scrollUntilVisible(suggestions, 200);
      await waitForWidget(tester, pike);
      expect(find.text('Select a waterbody for a forecast'), findsNothing);
      expect(pike, findsOneWidget);

      await tester.runAsync(
        () => sessions.changePoint(
          'guest',
          active.id,
          eventId: '20000000-0000-4000-8000-000000000001',
          point: null,
        ),
      );
      await tester.pumpAndSettle();
      expect((await tester.runAsync(current))!.waterbodyId, isNull);

      // Reopening from a card is another explicit choice, not a history edit.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await mount(tester, input: selected);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      expect((await tester.runAsync(current))!.waterbodyId, bodyId);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await mount(tester);
      await tester.scrollUntilVisible(suggestions, 200);
      await waitForWidget(tester, pike);
      expect((await tester.runAsync(current))!.waterbodyId, bodyId);
      expect(pike, findsOneWidget);
      final original = await tester.runAsync(
        () => sessions.watchById('guest', active.id).first,
      );
      expect(original!.input.waterbodyId, isNull);
      expect(original.input.placeName, 'Original private place');
    },
  );

  testWidgets('camera cancellation leaves guest without a session or marks', (
    tester,
  ) async {
    photos.capture = () async =>
        const FishingPlaceCaptureResult(FishingPlacePhotoStatus.cancelled);
    await mount(tester);
    await tester.tap(find.byKey(const ValueKey('fishing-place-camera')));
    await tester.pumpAndSettle();
    expect(photos.calls, 1);
    expect(await db.select(db.fishingSessions).get(), isEmpty);
    expect(await db.select(db.fishingEvents).get(), isEmpty);
    expect(find.byKey(const ValueKey('fishing-event-catch')), findsNothing);
    expect(find.byKey(const ValueKey('fishing-place')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('completed capture reveals active actions without a form', (
    tester,
  ) async {
    photos.capture = () async {
      final result = await sessions.startOrResume(
        'guest',
        FishingStartInput(placeName: 'Synthetic place'),
      );
      return FishingPlaceCaptureResult(
        FishingPlacePhotoStatus.captured,
        session: result!.session,
        sessionCreated: result.created,
      );
    };
    await mount(tester);
    await tester.tap(find.byKey(const ValueKey('fishing-place-camera')));
    await tester.pumpAndSettle();
    expect(await db.select(db.fishingSessions).get(), hasLength(1));
    expect(find.byKey(const ValueKey('fishing-event-catch')), findsOneWidget);
    expect(find.byKey(const ValueKey('fishing-event-move')), findsNothing);
    const previewPath = String.fromEnvironment('PHOTO_UI_PREVIEW');
    if (previewPath.isNotEmpty) {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('synthetic-preview')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(previewPath).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    expect(find.byKey(const ValueKey('fishing-place')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finish is compact, follows bait and requires confirmation', (
    tester,
  ) async {
    final started = await sessions.startOrResume(
      'guest',
      FishingStartInput(placeName: 'Synthetic finish place'),
    );
    await mount(tester);
    final finish = find.byKey(const ValueKey('fishing-complete'));
    await tester.ensureVisible(finish);
    expect(
      find.descendant(of: finish, matching: find.byIcon(Icons.close)),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(finish).dy,
      greaterThan(
        tester
            .getBottomLeft(find.byKey(const ValueKey('fishing-event-bait')))
            .dy,
      ),
    );
    await tester.tap(finish);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(
      (await sessions.watchActive('guest').first)?.id,
      started!.session.id,
    );
    await tester.tap(finish);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fishing-complete-confirm')));
    await tester.pumpAndSettle();
    final saved = await sessions.watchById('guest', started.session.id).first;
    expect(saved?.status, 'completed');
    expect(saved?.endedAt, isNotNull);
    expect(await db.select(db.fishingSessions).get(), hasLength(1));
    expect(await db.select(db.fishingEvents).get(), isEmpty);
    expect(find.byKey(const ValueKey('fishing-event-catch')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old confirmation cannot finish after the owner epoch changes', (
    tester,
  ) async {
    final started = await sessions.startOrResume(
      'guest',
      FishingStartInput(placeName: 'Synthetic finish privacy'),
    );
    await mount(tester);
    final finish = find.byKey(const ValueKey('fishing-complete'));
    await tester.ensureVisible(finish);
    await tester.pumpAndSettle();
    await tester.tap(finish);
    await tester.pumpAndSettle();
    access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 2,
    );
    container.invalidate(mediaOwnerContextProvider);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fishing-complete-confirm')));
    await tester.pumpAndSettle();
    final row = (await db.select(db.fishingSessions).get()).single;
    expect(row.id, started!.session.id);
    expect(row.status, 'active');
    expect(tester.takeException(), isNull);
  });

  testWidgets('photo grid waits for its verified image dimensions', (
    tester,
  ) async {
    final result = await sessions.startOrResume(
      'guest',
      FishingStartInput(placeName: 'Synthetic place'),
    );
    final photo = FishingPlacePhoto(
      ownerId: 'guest',
      id: '10000000-0000-4000-8000-000000000001',
      sessionId: result!.session.id,
      mediaId: '10000000-0000-4000-8000-000000000002',
      version: 1,
      localProcessedSha256: 'a' * 64,
      linkedAt: DateTime.utc(2026, 12, 3),
      source: 'camera',
    );
    final manifests = StreamController<List<MediaAsset>>();
    addTearDown(() => unawaited(manifests.close()));
    manifests.add([]);
    container.dispose();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mediaOwnerContextProvider.overrideWith((_) => access),
        fishingOwnerProvider.overrideWith((ref) {
          return ref.watch(mediaOwnerContextProvider).ownerId;
        }),
        fishingSessionRepositoryProvider.overrideWithValue(sessions),
        fishingPlacePhotoRepositoryProvider.overrideWithValue(photos),
        fishingPlacePhotosProvider.overrideWith((ref, key) {
          return Stream.value([photo]);
        }),
        fishingPlaceImageProvider.overrideWith((ref, key) async {
          return cleanPhotoFixture();
        }),
        mediaAssetsProvider.overrideWith((ref, owner) => manifests.stream),
      ],
    );
    await mount(tester);
    expect(find.text('A1'), findsNothing);
    expect(find.byKey(const ValueKey('fishing-photo-frame')), findsNothing);
    manifests.add([
      MediaAsset(
        id: photo.mediaId,
        ownerId: 'guest',
        purpose: MediaPurpose.waterbody,
        state: MediaAssetState.ready,
        createdAt: photo.linkedAt,
        originalPath: null,
        keepOriginal: false,
        processed: MediaFileManifest(
          path: 'synthetic/processed.jpg',
          mime: 'image/jpeg',
          width: 8,
          height: 6,
          bytes: cleanPhotoFixture().length,
          sha256: photo.localProcessedSha256,
          targetMet: true,
        ),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('A1'), findsOneWidget);
    final frame = tester.getRect(
      find.byKey(const ValueKey('fishing-photo-frame')),
    );
    expect(frame.width / frame.height, closeTo(4 / 3, 0.001));
    expect(find.byKey(const ValueKey('fishing-place-analyze')), findsNothing);
    expect(find.textContaining('Sign in and verify'), findsNothing);
    expect(find.text('Choose a photo'), findsNothing);
    expect(find.text('Align depth map'), findsNothing);
    final settings = find.byKey(const ValueKey('fishing-photo-settings'));
    expect(tester.getTopRight(settings).dx, greaterThan(frame.center.dx));
    expect(tester.getTopRight(settings).dy, lessThan(frame.center.dy));
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.text('Choose a photo'), findsOneWidget);
    expect(find.text('Align depth map'), findsOneWidget);
    await tester.tapAt(const Offset(10, 350));
    await tester.pumpAndSettle();
    final signInInfo = find.byKey(
      const ValueKey('photo-analysis-sign-in-info'),
    );
    await tester.scrollUntilVisible(signInInfo, 80);
    expect(signInInfo, findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('depths opens existing map at cached body without GPS', (
    tester,
  ) async {
    const bodyId = '10000000-0000-4000-8000-000000000010';
    final input = FishingStartInput(waterbodyId: bodyId);
    final facts = WaterbodyFacts(
      summary: const WaterbodySummary(id: bodyId, name: null, distanceM: null),
      depths: WaterbodyDepths.fromJson({
        'mode': 'none',
        'zones': {'type': 'FeatureCollection', 'features': <Object?>[]},
      }),
      fetchedAt: DateTime.utc(2026, 12, 3),
      details: const WaterbodyDetails(
        kind: WaterbodyKind.lake,
        areaM2: null,
        centroidLatitude: 50,
        centroidLongitude: 20,
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => FishingPhotoScreen(initialInput: input),
        ),
        GoRoute(
          path: '/map',
          builder: (_, _) =>
              const Scaffold(body: Text('Existing depth map fixture')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ProviderScope(
          overrides: [
            waterbodyFactsProvider.overrideWith(
              (ref, key) => Stream.value(facts),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('fishing-place-depths'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Existing depth map fixture'), findsOneWidget);
    final focus = ProviderScope.containerOf(
      tester.element(find.text('Existing depth map fixture')),
    ).read(mapFocusProvider);
    expect(focus?.latitude, 50);
    expect(focus?.longitude, 20);
    expect(input.point, isNull);
    expect(await db.select(db.fishingSessions).get(), isEmpty);
  });

  testWidgets('owner epoch change hides old capture and ignores completion', (
    tester,
  ) async {
    final pending = Completer<FishingPlaceCaptureResult>();
    photos.capture = () => pending.future;
    await mount(tester);
    await tester.tap(find.byKey(const ValueKey('fishing-place-camera')));
    await tester.pump();
    access = const MediaOwnerContext(
      ownerId: null,
      cloudAllowed: false,
      sessionEpoch: 2,
    );
    container.invalidate(mediaOwnerContextProvider);
    await tester.pump();
    expect(find.byKey(const ValueKey('fishing-place-camera')), findsNothing);
    pending.complete(
      const FishingPlaceCaptureResult(FishingPlacePhotoStatus.unavailable),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(await db.select(db.fishingSessions).get(), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
