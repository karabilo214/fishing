import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/catches/presentation/catch_detail_editor.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_events_panel.dart';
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

void fishingUrgentUiTests() {
  group('Fishing action and catch UI regressions', () {
    late FishingFixture fixture;
    late MediaVault vault;
    late MediaRepository media;
    late CatchRepository catches;
    late Directory directory;
    late Dio dio;
    late FishingSession session;
    var httpCalls = 0;
    setUp(() async {
      fixture = FishingFixture();
      await fixture.prepare();
      vault = MediaVault(NativeDatabase.memory());
      directory = await Directory.systemTemp.createTemp('urgent-ui-fixture-');
      httpCalls = 0;
      dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            httpCalls++;
            handler.reject(DioException(requestOptions: request));
          },
        ),
      );
      media = MediaRepository(
        vault: vault,
        api: ApiClient(dio),
        context: () => MediaOwnerContext(
          ownerId: fixture.owner,
          sessionEpoch: fixture.epoch,
          cloudAllowed: false,
        ),
        files: MediaFiles(root: () async => directory),
        processor: FakeProcessor(),
        picker: ImagePicker(),
      );
      catches = CatchRepository(
        fixture.db,
        sessions: fixture.repository,
        isOwner: (owner) => owner == fixture.owner,
        epoch: () => fixture.epoch,
        clock: () => fixture.now,
        validateNewCatchPhotos: (owner, ids) async => [
          for (final id in ids)
            CatchPhotoBinding(
              mediaId: id,
              localProcessedSha256: (await media.read(
                owner,
                id,
              ))!.processed!.sha256,
            ),
        ],
      );
      session = (await fixture.repository.startOrResume(
        guestUserId,
        FishingStartInput(placeName: 'Synthetic urgent shore'),
      ))!.session;
    });
    tearDown(() async {
      catches.dispose();
      media.dispose();
      dio.close(force: true);
      await vault.close();
      await fixture.close();
      await directory.delete(recursive: true);
    });
    Future<ProviderContainer> mount(
      WidgetTester tester, {
      Widget? child,
      bool accessible = false,
      double scale = 1,
    }) async {
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(fixture.db),
          mediaVaultProvider.overrideWithValue(vault),
          mediaRepositoryProvider.overrideWithValue(media),
          mediaOwnerContextProvider.overrideWith(
            (ref) => ref.watch(fixtureAccessProvider),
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
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                accessibleNavigation: accessible,
              ),
              child: child!,
            ),
            home:
                child ??
                Scaffold(
                  bottomNavigationBar: const SizedBox(
                    height: 56,
                    child: Text('Synthetic navigation'),
                  ),
                  body: Navigator(
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        body: SingleChildScrollView(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: FishingEventsPanel(session: session),
                          ),
                        ),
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

    Future<void> show(WidgetTester tester, Finder finder) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      if (finder.evaluate().isEmpty) {
        final state = tester.state<ScrollableState>(
          find.byType(Scrollable).last,
        );
        state.position.jumpTo(0);
        await tester.pumpAndSettle();
      }
      await revealFishing(tester, finder);
    }

    testWidgets(
      'Catch has a gap before equal-width Move and Add actions at 2x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = await mount(tester, scale: 2);
        final caught = tester.getRect(
          find.byKey(const ValueKey('fishing-event-catch')),
        );
        final moved = tester.getRect(
          find.byKey(const ValueKey('fishing-event-move')),
        );
        final add = tester.getRect(
          find.byKey(const ValueKey('fishing-catch-add')),
        );
        expect(moved.top - caught.bottom, greaterThanOrEqualTo(12));
        expect(moved.top, add.top);
        expect(moved.height, add.height);
        expect(moved.width, add.width);
        expect(add.left - moved.right, greaterThanOrEqualTo(12));
        expect(caught.width, moved.width + 12 + add.width);
        expect(tester.takeException(), isNull);
        await unmountFishing(tester, container);
        session = (await tester.runAsync<FishingSession?>(
          () => fixture.repository.complete(guestUserId, session.id),
        ))!;
        final completedContainer = await mount(tester, scale: 2);
        expect(find.byKey(const ValueKey('fishing-event-move')), findsNothing);
        expect(
          tester.getRect(find.byKey(const ValueKey('fishing-catch-add'))).width,
          caught.width,
        );
        await unmountFishing(tester, completedContainer);
      },
    );

    testWidgets('latest timed Undo cancels only the latest mark', (
      tester,
    ) async {
      final container = await mount(tester);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-bite')),
      );
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-bite')),
      );
      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();
      final activity = (await tester.runAsync(
        () => fixture.repository.watchActivity(guestUserId, session.id).first,
      ))!;
      expect(activity.events, hasLength(2));
      expect(activity.events.first.deleted, isFalse);
      expect(activity.events.last.deleted, isTrue);
      expect(activity.biteMarks, 1);
      await unmountFishing(tester, container);
    });

    testWidgets('mark snackbar times out even with accessible navigation', (
      tester,
    ) async {
      final container = await mount(tester, accessible: true);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-bite')),
      );
      expect(find.text('Mark saved'), findsOneWidget);
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).persist, isFalse);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Mark saved'), findsNothing);
      await unmountFishing(tester, container);
    });

    testWidgets(
      'mark notice cannot follow navigation and cover photo Confirm',
      (tester) async {
        final container = await mount(tester);
        await tapFishing(
          tester,
          find.byKey(const ValueKey('fishing-event-bite')),
        );
        await tapFishing(
          tester,
          find.byKey(const ValueKey('fishing-catch-add')),
        );
        expect(find.text('Mark saved'), findsNothing);
        final photos = find.widgetWithText(OutlinedButton, 'Private photos: 0');
        await show(tester, photos);
        await tester.tap(photos);
        await tester.pumpAndSettle();
        final confirm = find.widgetWithText(FilledButton, 'Confirm');
        await show(tester, confirm);
        expect(confirm.hitTestable(), findsOneWidget);
        expect(find.text('Mark saved'), findsNothing);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(find.text('Catch details'), findsOneWidget);
        expect(
          (await tester.runAsync(
            () =>
                fixture.repository.watchActivity(guestUserId, session.id).first,
          ))!.biteMarks,
          1,
        );
        expect(httpCalls, 0);
        await unmountFishing(tester, container);
      },
    );

    testWidgets('catch editor action regions retain a consistent 12px rhythm', (
      tester,
    ) async {
      final id = const Uuid().v4();
      await fixture.repository.recordCatch(
        guestUserId,
        session.id,
        eventId: id,
      );
      final container = await mount(
        tester,
        child: CatchDetailEditor(
          owner: guestUserId,
          sessionId: session.id,
          eventId: id,
        ),
      );
      final photos = find.widgetWithText(OutlinedButton, 'Private photos: 0');
      await show(tester, photos);
      final time = find.text(
        'The mark time is separate. Adding a photo '
        'does not establish the catch time.',
      );
      final tackle = find.widgetWithText(OutlinedButton, 'Tackle used');
      final ai = find.text('Saved AI estimates');
      final choose = find.widgetWithText(
        OutlinedButton,
        'Choose a saved result',
      );
      expect(
        tester.getRect(photos).top - tester.getRect(time).bottom,
        greaterThanOrEqualTo(12),
      );
      expect(
        tester.getRect(tackle).top - tester.getRect(photos).bottom,
        greaterThanOrEqualTo(12),
      );
      expect(
        tester.getRect(ai).top - tester.getRect(tackle).bottom,
        greaterThanOrEqualTo(12),
      );
      expect(
        tester.getRect(choose).top - tester.getRect(ai).bottom,
        greaterThanOrEqualTo(12),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('catch-notes'))).top -
            tester.getRect(choose).bottom,
        greaterThanOrEqualTo(12),
      );
      await show(tester, find.byKey(const ValueKey('catch-delete')));
      expect(
        tester.getRect(find.byKey(const ValueKey('catch-delete'))).top -
            tester.getRect(find.byKey(const ValueKey('catch-save'))).bottom,
        greaterThanOrEqualTo(12),
      );
      await unmountFishing(tester, container);
    });

    testWidgets('catch journal shows an owned local photo '
        'and rejects changed source bytes', (tester) async {
      final id = const Uuid().v4();
      final photo = (await tester.runAsync(() async {
        final source = File('${directory.path}/source.jpg');
        await source.writeAsBytes(cleanPhotoFixture());
        return await media.importPicked(
          guestUserId,
          MediaPurpose.fish,
          XFile(source.path),
        );
      }))!;
      await fixture.repository.recordCatch(
        guestUserId,
        session.id,
        eventId: id,
      );
      await catches.save(
        guestUserId,
        session.id,
        id,
        input: CatchDetailsInput(photoIds: [photo]),
        baseVersion: null,
      );
      final container = await mount(tester);
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-event-journal')),
      );
      for (var i = 0; i < 50 && find.byType(Image).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.byType(Image), findsOneWidget);
      expect(tester.widget<Image>(find.byType(Image)).image, isA<FileImage>());
      final row = (await tester.runAsync(
        () =>
            (vault.select(vault.vaultAssets)..where(
                  (row) =>
                      row.ownerId.equals(guestUserId) & row.id.equals(photo),
                ))
                .getSingle(),
      ))!;
      final payload = jsonDecode(row.payload) as Map<String, Object?>;
      (payload['processed']! as Map<String, Object?>)['sha256'] = '0' * 64;
      await tester.runAsync(
        () =>
            (vault.update(vault.vaultAssets)..where(
                  (row) =>
                      row.ownerId.equals(guestUserId) & row.id.equals(photo),
                ))
                .write(
                  VaultAssetsCompanion(payload: Value(jsonEncode(payload))),
                ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(find.text('Photo unavailable — remove reference'), findsOneWidget);
      expect(httpCalls, 0);
      await unmountFishing(tester, container);
    });
  });
}

void main() => fishingUrgentUiTests();
