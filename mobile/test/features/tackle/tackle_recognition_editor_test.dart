import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/features/tackle/data/tackle_recognition_repository.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_recognition.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_editor.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'recognition_fixture.dart';
import 'tackle_repository_test.dart' show item;

class DeleteOnAttachRead extends MediaRepository {
  new(this.source)
    : super(
        vault: source.vault,
        api: source.api,
        context: source.context,
        files: source.files,
        processor: source.processor,
        picker: source.picker,
      );
  final MediaRepository source;
  @override
  Future<MediaAsset?> read(String owner, String id) async {
    await source.applyRemoteMetadata(owner, id, '2', null);
    return await source.read(owner, id);
  }
}

void main() {
  late RecognitionFixture fixture;
  late String request;
  setUp(() async {
    fixture = RecognitionFixture();
    await fixture.prepare();
    request = (await fixture.recognition.start(fixture.mediaId, 'en'))!;
    await fixture.recognition.poll(recognitionOwner, request);
  });
  tearDown(() async => await fixture.close());
  Future<ProviderContainer> pumpEditor(
    WidgetTester tester, {
    String? itemId,
    Set<String> fields = const {'name', 'category'},
  }) async {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(fixture.db),
        mediaOwnerContextProvider.overrideWithValue(fixture.access),
        mediaRepositoryProvider.overrideWithValue(fixture.media),
        tackleRecognitionRepositoryProvider.overrideWithValue(
          fixture.recognition,
        ),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
      ],
    );
    addTearDown(container.dispose);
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
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('Open'),
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TackleEditor(
                      ownerId: recognitionOwner,
                      itemId: itemId,
                      recognitionSelection: TackleRecognitionSelection(
                        requestId: request,
                        fields: fields,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> pressSave(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('Save'),
      400,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('tackle-form-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('confirmed proposal changes draft only until the ordinary Save', (
    tester,
  ) async {
    await pumpEditor(tester);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('tackle-name')))
          .controller!
          .text,
      'Proposed lure',
    );
    expect(await fixture.db.select(fixture.db.tackleItems).get(), isEmpty);
    await pressSave(tester);
    final row = (await fixture.db.select(fixture.db.tackleItems).get()).single;
    expect(row.payload, contains('Proposed lure'));
    expect(row.payload, contains('"photo_ids":[]'));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets('remote edit after Apply is not overwritten by Save', (
    tester,
  ) async {
    final repo = TackleRepository(
      fixture.db,
      isOwner: (id) => id == recognitionOwner,
      epoch: () => 1,
    );
    final value = item(recognitionOwner);
    await repo.create(value);
    await pumpEditor(tester, itemId: value.id, fields: const {'name'});
    await repo.update(
      recognitionOwner,
      value.id,
      (latest) => latest.change({'name': 'New local name'}),
    );
    await pressSave(tester);
    expect(find.textContaining('Some fields changed'), findsOneWidget);
    expect(
      (await repo.watch(recognitionOwner, value.id).first)!.name,
      'New local name',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'source deleted during attachment preparation leaves the form unchanged',
    (tester) async {
      final proxy = DeleteOnAttachRead(fixture.media);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(fixture.db),
          mediaOwnerContextProvider.overrideWithValue(fixture.access),
          mediaRepositoryProvider.overrideWithValue(proxy),
          tackleRecognitionRepositoryProvider.overrideWithValue(
            fixture.recognition,
          ),
          displayUnitsProvider.overrideWithValue(
            const AsyncData(DisplayUnits()),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        proxy.dispose();
      });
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
            home: TackleEditor(
              ownerId: recognitionOwner,
              recognitionSelection: TackleRecognitionSelection(
                requestId: request,
                fields: const {'name'},
                attachPhoto: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('tackle-name')),
      );
      expect(field.controller!.text, isEmpty);
      expect(await fixture.db.select(fixture.db.tackleItems).get(), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
