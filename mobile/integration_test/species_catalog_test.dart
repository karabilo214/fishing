import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/presentation/species_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/features/species/species_fixture.dart';

/// Memory-only database and synthetic catalog; no default app data or sources.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'guest downloads once and searches offline with provenance retained',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final dio = Dio();
      final repo = SpeciesRepository(db, ApiClient(dio));
      var online = true;
      var requests = 0;
      final rows = [
        speciesFixture(),
        speciesFixture(
          id: '00000000-0000-4000-8000-000000000002',
          scientific: 'Esox exemplaris',
          local: null,
        ),
      ];
      final metadata = speciesMetadata(rows);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests++;
            if (!online) {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.connectionError,
                ),
              );
              return;
            }
            if (request.path != '/species/catalog' &&
                request.path != '/species') {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.cancel,
                ),
              );
              return;
            }
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                statusCode: 200,
                data: request.path == '/species/catalog'
                    ? {'data': metadata}
                    : {
                        'data': rows,
                        'meta': {
                          'version': metadata['version'],
                          'content_sha256': metadata['content_sha256'],
                          'count': rows.length,
                          'next_after': null,
                        },
                      },
              ),
            );
          },
        ),
      );
      addTearDown(() async {
        repo.dispose();
        dio.close(force: true);
        await db.close();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [speciesRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            locale: Locale('ru'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: SpeciesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, 0);
      await tester.tap(find.byKey(const ValueKey('species-download')));
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(find.text('Рыба-пример / Второе имя'), findsOneWidget);
      expect(find.text('Perca exemplaris'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('species-search')),
        'второе',
      );
      await tester.pumpAndSettle();
      expect(requests, 2);
      await tester.tap(find.text('Рыба-пример / Второе имя'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Научное название: Perca exemplaris'),
        findsOneWidget,
      );
      expect(find.text('Открыть запись источника'), findsNothing);
      final saved = await tester.runAsync(
        () => repo.watchDetails(rows.first['id']! as String).first,
      );
      expect(saved!.taxon.data['source_records'], rows.first['source_records']);
      expect(requests, 2);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      online = false;
      await tester.ensureVisible(
        find.byKey(const ValueKey('species-download')),
      );
      await tester.tap(find.byKey(const ValueKey('species-download')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Обновление не завершено'), findsOneWidget);
      expect((await repo.watchCatalog().first).active!.count, 2);
      final before = requests;
      await tester.enterText(
        find.byKey(const ValueKey('species-search')),
        'Perca',
      );
      await tester.pumpAndSettle();
      expect(find.text('Perca exemplaris'), findsOneWidget);
      expect(requests, before);
      await db.clearAll();
      expect((await repo.watchSearch('').first).items, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
