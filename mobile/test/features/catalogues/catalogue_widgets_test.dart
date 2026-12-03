import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/presentation/species_details_screen.dart';
import 'package:fishtactix/features/tackle/data/tackle_category_repository.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_editor.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'catalogue_consumption_test.dart'
    show categoryFixture, curatedMetadata, curatedSpeciesFixture;

void main() => cataloguePublicationWidgetTest();

// Isolated synthetic fixture shared with native QA; no persistent app DB.
void cataloguePublicationWidgetTest() {
  late AppDatabase db;
  late Dio dio;
  late MediaVault vault;
  late SpeciesRepository species;
  late TackleCategoryRepository categories;
  late ProviderContainer container;
  late String speciesId;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    vault = MediaVault(NativeDatabase.memory());
    dio = Dio();
    final api = ApiClient(dio);
    species = SpeciesRepository(db, api);
    categories = TackleCategoryRepository(db, () => api);
    var online = true;
    final rows = [curatedSpeciesFixture()];
    final metadata = curatedMetadata(rows);
    speciesId = rows.single['id']! as String;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          if (!online) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
              ),
            );
            return;
          }
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              statusCode: 200,
              data: switch (request.path) {
                '/species/catalog' => {'data': metadata},
                '/species' => {
                  'data': rows,
                  'meta': {
                    'version': metadata['version'],
                    'content_sha256': metadata['version'],
                    'count': 1,
                    'next_after': null,
                  },
                },
                '/tackle/category-catalog' => {'data': categoryFixture()},
                _ => throw StateError('Unexpected synthetic request.'),
              },
            ),
          );
        },
      ),
    );
    await species.download();
    await categories.refresh();
    online = false;
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mediaVaultProvider.overrideWithValue(vault),
        apiClientProvider.overrideWithValue(api),
        speciesRepositoryProvider.overrideWithValue(species),
        tackleCategoryRepositoryProvider.overrideWithValue(categories),
        mediaOwnerContextProvider.overrideWithValue(
          const MediaOwnerContext(
            ownerId: 'guest',
            cloudAllowed: false,
            sessionEpoch: 1,
          ),
        ),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    species.dispose();
    categories.dispose();
    await db.close();
    await vault.close();
    dio.close();
  });
  testWidgets(
    'published editorial details and ordered category labels render offline',
    (tester) async {
      Widget shell(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: child,
        ),
      );
      try {
        await tester.pumpWidget(
          shell(SpeciesDetailsScreen(speciesId: speciesId)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Curated fish Δ'), findsWidgets);
        expect(find.text('FishTactix editorial explanation'), findsOneWidget);
        expect(find.text('Editorial explanation'), findsOneWidget);
        await tester.pumpWidget(shell(const TackleEditor(ownerId: 'guest')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('tackle-category')));
        await tester.pumpAndSettle();
        expect(find.text('Published rods'), findsWidgets);
        expect(find.text('Published other'), findsWidgets);
        expect(
          tester.getTopLeft(find.text('Published other').last).dy,
          lessThan(tester.getTopLeft(find.text('Published rods').last).dy),
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
}
