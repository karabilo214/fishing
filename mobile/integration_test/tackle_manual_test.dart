import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/tackle_media_worker.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/features/media/media_fixture.dart';
import '../test/features/media/media_repository_test.dart' show FakeProcessor;

/// Isolated offline UI smoke; host runs this with --no-uninstall.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('guest manually saves gear with privately prepared photo', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    final vault = MediaVault(NativeDatabase.memory());
    final directory = Directory.systemTemp.createTempSync(
      'tackle-native-fixture-',
    );
    final dio = Dio();
    var requests = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests++;
          handler.reject(
            DioException(
              requestOptions: request,
              type: DioExceptionType.cancel,
            ),
          );
        },
      ),
    );
    const access = MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 1,
    );
    final media = MediaRepository(
      vault: vault,
      api: ApiClient(dio),
      context: () => access,
      files: MediaFiles(root: () async => directory),
      processor: FakeProcessor(),
      picker: ImagePicker(),
    );
    final source = File('${directory.path}/source.jpg');
    await source.writeAsBytes(cleanPhotoFixture());
    final photoId = await media.importPicked(
      'guest',
      MediaPurpose.tackle,
      XFile(source.path),
    );
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mediaVaultProvider.overrideWithValue(vault),
        mediaRepositoryProvider.overrideWithValue(media),
        mediaOwnerContextProvider.overrideWithValue(access),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
      ],
    );
    addTearDown(() async {
      container.dispose();
      media.dispose();
      dio.close(force: true);
      await vault.close();
      await db.close();
      directory.deleteSync(recursive: true);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: TackleScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add tackle'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tackle-name')),
      'Synthetic tackle',
    );
    await tester.tap(find.byKey(const ValueKey('tackle-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rods').last);
    await tester.pumpAndSettle();
    final form = find
        .descendant(
          of: find.byKey(const ValueKey('tackle-form-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Photos: 0'),
      400,
      scrollable: form,
    );
    await tester.tap(find.text('Photos: 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Save'), 200, scrollable: form);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic tackle'), findsOneWidget);
    final row = (await db.select(db.tackleItems).get()).single;
    expect(row.payload, contains(photoId));
    expect(await db.select(db.outbox).get(), isEmpty);
    await tester.tap(find.text('Synthetic tackle'));
    await tester.pumpAndSettle();
    final deleteButton = find.text('Delete tackle');
    final deleteForm = find
        .descendant(
          of: find.byKey(const ValueKey('tackle-form-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(deleteButton, 400, scrollable: deleteForm);
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Also delete attached photos'));
    await tester.tap(find.text('Delete tackle').last);
    await tester.pumpAndSettle();
    expect(await db.select(db.tackleItems).get(), isEmpty);
    final deletion = (await db.select(db.tackleMediaIntents).get()).single;
    expect(deletion.action, 'delete');
    expect(deletion.state, 'ready');
    await TackleMediaWorker(
      db: db,
      media: media,
      context: () => access,
    ).runOnce();
    expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
    expect(await media.read('guest', photoId), isNull);
    expect(source.existsSync(), isTrue);
    expect(requests, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
