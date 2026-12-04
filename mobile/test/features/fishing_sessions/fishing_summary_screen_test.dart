import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_summary_panel.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../media/media_fixture.dart';
import '../media/media_repository_test.dart' show FakeProcessor;
import 'fishing_session_screen_test.dart';

void fishingSummaryWidgetTests() {
  group('Factual fishing summary', () {
    late FishingFixture fixture;
    late CatchRepository catches;
    late String sessionId;
    late MediaVault vault;
    MediaRepository? media;
    Directory? directory;
    Dio? dio;
    var httpCalls = 0;
    final bindings = <String, CatchPhotoBinding>{};
    setUp(() async {
      fixture = FishingFixture();
      vault = MediaVault(NativeDatabase.memory());
      media = null;
      directory = null;
      dio = null;
      httpCalls = 0;
      bindings.clear();
      await fixture.prepare();
      catches = CatchRepository(
        fixture.db,
        sessions: fixture.repository,
        isOwner: (owner) => owner == fixture.owner,
        epoch: () => fixture.epoch,
        clock: () => fixture.now,
        validateNewCatchPhotos: (_, ids) async => [
          for (final id in ids)
            bindings[id] ??
                CatchPhotoBinding(mediaId: id, localProcessedSha256: 'a' * 64),
        ],
      );
      sessionId = (await fixture.repository.startOrResume(
        guestUserId,
        FishingStartInput(placeName: 'Synthetic summary shore'),
      ))!.session.id;
    });
    tearDown(() async {
      catches.dispose();
      media?.dispose();
      dio?.close(force: true);
      await vault.close();
      await directory?.delete(recursive: true);
      await fixture.close();
    });

    Future<ProviderContainer> mount(
      WidgetTester tester, {
      double scale = 1,
    }) async {
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(fixture.db),
          mediaVaultProvider.overrideWithValue(vault),
          mediaOwnerContextProvider.overrideWith(
            (ref) => ref.watch(fixtureAccessProvider),
          ),
          mediaAssetsProvider.overrideWith(
            (ref, owner) => media?.watchAll(owner) ?? Stream.value([]),
          ),
          mediaRepositoryProvider.overrideWith(
            (ref) => media ?? (throw StateError('No media I/O expected')),
          ),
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
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FishingSummaryPanel(
                    owner: guestUserId,
                    sessionId: sessionId,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    Future<String> add({CatchDetailsInput? input, bool late = false}) async {
      final id = const Uuid().v4();
      if (!late) {
        await fixture.repository.recordCatch(
          guestUserId,
          sessionId,
          eventId: id,
        );
      }
      if (input != null || late) {
        final result = await catches.save(
          guestUserId,
          sessionId,
          id,
          input: input ?? CatchDetailsInput(),
          baseVersion: null,
          createEvent: late,
        );
        expect(result.saved, isTrue);
      }
      return id;
    }

    Future<void> complete() async {
      fixture.now = fixture.now.add(const Duration(minutes: 65));
      await fixture.repository.complete(guestUserId, sessionId);
    }

    testWidgets('empty record keeps catch and bite completeness unknown', (
      tester,
    ) async {
      await complete();
      final container = await mount(tester);
      expect(
        find.textContaining('Recording completeness is unknown.'),
        findsNothing,
      );
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-summary-help')),
      );
      expect(
        find.textContaining('Recording completeness is unknown.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Bite marks: 0'), findsOneWidget);
      expect(find.text('Catch marks: 0'), findsOneWidget);
      expect(
        find.text('Subtotal of stated fish quantities: Not stated'),
        findsOneWidget,
      );
      expect(find.textContaining('not measured fishing effort'), findsNothing);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-summary-duration-help')),
      );
      expect(
        find.textContaining('not measured fishing effort'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-summary-catches')),
      );
      expect(
        find.text('No catch marks recorded. The actual catch remains unknown.'),
        findsOneWidget,
      );
      await unmountFishing(tester, container);
    });

    testWidgets(
      'known subtotals, missing quantities and late records remain distinct',
      (tester) async {
        await fixture.repository.recordBite(
          guestUserId,
          sessionId,
          eventId: const Uuid().v4(),
        );
        await add(
          input: CatchDetailsInput(
            quantity: 4,
            outcomes: CatchOutcomes(retained: 2, released: 1, unknown: 1),
            groupTotalWeightKg: 1.2,
            individuals: [
              CatchIndividualActual(
                id: const Uuid().v4(),
                actualLengthM: 0.3,
                actualWeightKg: 0.2,
              ),
            ],
          ),
        );
        await complete();
        await add(late: true);
        final container = await mount(tester);
        expect(find.text('Bite marks: 3'), findsOneWidget);
        expect(find.text('Catch marks: 2'), findsOneWidget);
        expect(
          find.text('Subtotal of stated fish quantities: 4'),
          findsOneWidget,
        );
        expect(
          find.text('Catch cards without a stated quantity: 1'),
          findsOneWidget,
        );
        expect(
          find.text('Catch cards added after completion: 1'),
          findsOneWidget,
        );
        await tapFishing(
          tester,
          find.byKey(const ValueKey('fishing-summary-outcomes')),
        );
        expect(find.text('Retained: 2'), findsOneWidget);
        expect(find.text('Released: 1'), findsOneWidget);
        expect(find.text('Unknown outcome: 1'), findsOneWidget);
        expect(
          find.text('Catch cards without recorded outcomes: 1'),
          findsOneWidget,
        );
        await revealFishing(
          tester,
          find.byKey(const ValueKey('fishing-summary-groups')),
        );
        await tester.tap(find.byKey(const ValueKey('fishing-summary-groups')));
        await tester.pumpAndSettle();
        expect(find.text('1.2\u00a0kg'), findsOneWidget);
        await tapFishing(
          tester,
          find.byKey(const ValueKey('fishing-summary-individuals')),
        );
        expect(find.text('Measured length: 0.3\u00a0m'), findsOneWidget);
        expect(find.text('Measured weight: 200\u00a0g'), findsOneWidget);
        await tapFishing(
          tester,
          find.byKey(const ValueKey('fishing-summary-catches')),
        );
        expect(find.text('Added after the session ended'), findsOneWidget);
        expect(
          find.text('Time caught (optional): Not stated'),
          findsNWidgets(2),
        );
        await unmountFishing(tester, container);
      },
    );

    testWidgets('editing and deleting a catch updates the open summary '
        'without changing initial facts', (tester) async {
      final id = await add(input: CatchDetailsInput(quantity: 2));
      await complete();
      final before = await fixture.repository
          .watchById(guestUserId, sessionId)
          .first;
      final snapshot = jsonEncode(before!.initialSnapshot.toJson());
      final container = await mount(tester);
      expect(
        find.text('Subtotal of stated fish quantities: 2'),
        findsOneWidget,
      );
      final old = (await tester.runAsync(() => catches.read(guestUserId, id)))!;
      await tester.runAsync(
        () => catches.save(
          guestUserId,
          sessionId,
          id,
          input: CatchDetailsInput(quantity: 5),
          baseVersion: old.version,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Subtotal of stated fish quantities: 5'),
        findsOneWidget,
      );
      final changed = (await tester.runAsync(
        () => catches.read(guestUserId, id),
      ))!;
      await tester.runAsync(
        () => catches.delete(
          guestUserId,
          sessionId,
          id,
          baseVersion: changed.version,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Catch marks: 0'), findsOneWidget);
      final after = await tester.runAsync(
        () => fixture.repository.watchById(guestUserId, sessionId).first,
      );
      expect(jsonEncode(after!.initialSnapshot.toJson()), snapshot);
      await unmountFishing(tester, container);
    });

    testWidgets(
      'missing private thumbnail is explicit and its catch card still opens',
      (tester) async {
        final photo = const Uuid().v4();
        final id = await add(input: CatchDetailsInput(photoIds: [photo]));
        await complete();
        final container = await mount(tester);
        await tapFishing(
          tester,
          find.byKey(const ValueKey('fishing-summary-catches')),
        );
        expect(
          find.text('Photo unavailable — remove reference'),
          findsOneWidget,
        );
        await tapFishing(tester, find.text('Open catch card').first);
        expect(find.text('Catch details'), findsOneWidget);
        final detail = await tester.runAsync(
          () => catches.read(guestUserId, id),
        );
        expect(detail!.input.photoIds, [photo]);
        await unmountFishing(tester, container);
      },
    );

    testWidgets('owned local thumbnail uses no network requests', (
      tester,
    ) async {
      final thumbnailPath = (await tester.runAsync(() async {
        directory = await Directory.systemTemp.createTemp(
          'summary-photo-fixture-',
        );
        dio = Dio();
        dio!.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              httpCalls++;
              handler.reject(DioException(requestOptions: request));
            },
          ),
        );
        media = MediaRepository(
          vault: vault,
          api: ApiClient(dio!),
          context: () => MediaOwnerContext(
            ownerId: fixture.owner,
            sessionEpoch: fixture.epoch,
            cloudAllowed: false,
          ),
          files: MediaFiles(root: () async => directory!),
          processor: FakeProcessor(),
          picker: ImagePicker(),
        );
        final source = File('${directory!.path}/synthetic.jpg');
        await source.writeAsBytes(cleanPhotoFixture());
        final photo = await media!.importPicked(
          guestUserId,
          MediaPurpose.fish,
          XFile(source.path),
        );
        final asset = (await media!.read(guestUserId, photo))!;
        bindings[photo] = CatchPhotoBinding(
          mediaId: photo,
          localProcessedSha256: asset.processed!.sha256,
        );
        await add(input: CatchDetailsInput(photoIds: [photo]));
        await complete();
        return asset.thumbnail!.path;
      }))!;
      final container = await mount(tester);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-summary-catches')),
      );
      for (
        var attempt = 0;
        find.byType(Image).evaluate().isEmpty && attempt < 50;
        attempt++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<FileImage>());
      final local = (image.image as FileImage).file;
      expect(local.path.startsWith(directory!.path), isTrue);
      expect(local.path.endsWith(thumbnailPath), isTrue);
      expect(httpCalls, 0);
      await unmountFishing(tester, container);
    });

    testWidgets(
      'owner reentry immediately hides the previous private summary',
      (tester) async {
        await add(
          input: CatchDetailsInput(
            species: CatchSpecies(scientificName: 'Synthetic private species'),
          ),
        );
        await complete();
        final container = await mount(tester);
        await tapFishing(
          tester,
          find.byKey(const ValueKey('fishing-summary-catches')),
        );
        expect(find.text('Synthetic private species'), findsOneWidget);
        fixture.epoch++;
        container.read(fixtureAccessProvider.notifier).reenter();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('fishing-summary')), findsNothing);
        expect(find.text('Synthetic private species'), findsNothing);
        await unmountFishing(tester, container);
      },
    );

    testWidgets('summary wraps on a narrow screen with large text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await complete();
      final container = await mount(tester, scale: 2);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-summary-outcomes')),
      );
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-summary-actions')),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Bait change marks: 0'), findsOneWidget);
      expect(find.text('Point change marks: 0'), findsOneWidget);
      await unmountFishing(tester, container);
    });
  });
}

void main() => fishingSummaryWidgetTests();
