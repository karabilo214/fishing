import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/species/presentation/species_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'species_fixture.dart';

void main() {
  late AppDatabase db;
  late Dio dio;
  late SpeciesRepository repo;
  var requests = 0;
  late List<Map<String, Object?>> rows;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dio = Dio();
    repo = SpeciesRepository(db, ApiClient(dio));
    requests = 0;
    rows = [
      speciesFixture(scientific: 'Perca fluviatilis'),
      speciesFixture(
        id: '00000000-0000-4000-8000-000000000002',
        scientific: 'Pollachius virens',
        local: null,
      ),
      speciesFixture(
        id: '00000000-0000-4000-8000-000000000003',
        scientific: 'Cottus gobio',
        local: null,
      ),
    ];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests++;
          final metadata = speciesMetadata(rows);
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
  });
  tearDown(() async {
    repo.dispose();
    dio.close(force: true);
    await db.close();
  });
  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    SpeciesCatalogStatus? frozen,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          speciesRepositoryProvider.overrideWithValue(repo),
          if (frozen != null)
            speciesCatalogProvider.overrideWith((ref) => Stream.value(frozen)),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const SpeciesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> clean(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('guest sees not-downloaded state without any automatic network', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('Справочник ещё не загружен'), findsOneWidget);
    expect(requests, 0);
    expect(find.byType(IconButton), findsWidgets);
    await clean(tester);
  });
  testWidgets(
    'saved catalog searches local variants offline without source panels',
    (tester) async {
      await tester.runAsync(repo.download);
      await pump(tester);
      final before = requests;
      expect(find.text('Источники и происхождение'), findsNothing);
      expect(find.text('Основные хищники'), findsOneWidget);
      expect(find.text('Окунь'), findsOneWidget);
      expect(find.text('Pollachius virens'), findsNothing);
      expect(find.text('Cottus gobio'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('species-search')),
        'окунь',
      );
      await tester.pumpAndSettle();
      expect(find.text('Окунь'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('species-search')),
        'ВТОРОЕ',
      );
      await tester.pumpAndSettle();
      expect(find.text('Окунь'), findsOneWidget);
      expect(requests, before);
      await tester.tap(find.text('Окунь'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Научное название: Perca fluviatilis'),
        findsOneWidget,
      );
      await tester.fling(
        find.byType(Scrollable).first,
        const Offset(0, -1200),
        2000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Источники и происхождение'), findsNothing);
      expect(find.text('Открыть запись источника'), findsNothing);
      expect(requests, before);
      expect(tester.takeException(), isNull);
      await clean(tester);
    },
  );
  testWidgets('new rows are not shown with stale catalog metadata', (
    tester,
  ) async {
    await tester.runAsync(repo.download);
    final old = (await tester.runAsync(() => repo.watchCatalog().first))!;
    rows.first['scientific_name'] = 'Changed source';
    await tester.runAsync(repo.download);
    await pump(tester, frozen: old);
    expect(find.text('Changed source'), findsNothing);
    await clean(tester);
  });
  testWidgets('missing localized name falls back to scientific name honestly', (
    tester,
  ) async {
    await tester.runAsync(repo.download);
    await pump(tester);
    await tester.tap(find.text('Море'));
    await tester.pumpAndSettle();
    expect(find.text('Perca fluviatilis'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('species-search')),
      'Pollachius',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('В справочнике нет названия на этом языке.'),
      findsNothing,
    );
    expect(find.text('Pollachius virens'), findsWidgets);
    expect(find.text('Cottus gobio'), findsNothing);
    await clean(tester);
  });
  testWidgets('narrow large-text catalog remains scrollable', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(repo.download);
    await pump(tester, textScale: 2);
    await tester.scrollUntilVisible(
      find.byKey(
        const ValueKey('species-00000000-0000-4000-8000-000000000001'),
      ),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    await clean(tester);
  });
}
