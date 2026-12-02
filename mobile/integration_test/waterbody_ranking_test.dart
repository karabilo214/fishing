import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/recommendations/data/device_timezone.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendations_section.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/core/network/fake_adapter.dart';
import '../test/features/recommendations/ranking_fixtures.dart';
import '../test/features/recommendations/recommendation_fixtures.dart';

/// Native synthetic flow; no real account, persistent app data or AI provider.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native timezone and explicit comparison work without paid AI', (
    tester,
  ) async {
    final timezone = await tester.runAsync(() => const DeviceTimezone().read());
    expect(timezone, isNotNull);
    expect(timezone == 'UTC' || timezone!.contains('/'), isTrue);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(
      () => db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': testOwner, 'email_verified': true}),
            ),
          ),
    );
    final data = rankingDelivery();
    final first = (data['ranking']! as List).first as Map;
    first['title'] = 'Условный выбор';
    first['reason'] =
        'Синтетический пример объяснения для проверки интерфейса.';
    final adapter = FakeAdapter()
      ..on('GET', '/recommendations', (_) => json(200, {'data': null}))
      ..on('GET', '/recommendations/ranking', (_) => json(200, {'data': data}))
      ..on(
        'POST',
        '/recommendations/ranking/generate',
        (_) => json(503, {
          'code': 'ai_provider_unavailable',
          'title': 'AI disabled in the native test',
        }),
      );
    SuggestedWaterbody lake(String id, String name) => SuggestedWaterbody(
      id: id,
      name: name,
      kind: 'lake',
      areaM2: null,
      latitude: null,
      longitude: null,
      distanceM: null,
      favorite: false,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          displayUnitsProvider.overrideWithValue(
            const AsyncData(DisplayUnits()),
          ),
          apiClientProvider.overrideWithValue(
            ApiClient(
              Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
                ..httpClientAdapter = adapter,
            ),
          ),
          recommendationOwnerProvider.overrideWithValue(testOwner),
          recommendationClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 12, 2, 12),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('ru'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            appBar: AppBar(title: const Text('Проверка сравнения')),
            body: SingleChildScrollView(
              child: RecommendationsSection(
                waterbodies: [
                  lake(testWaterbody, 'Первое озеро'),
                  lake(otherWaterbody, 'Второе озеро'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 30 && find.text('1. Второе озеро').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('1. Второе озеро'), findsOneWidget);
    expect(
      adapter.requests.every((request) => request.method == 'GET'),
      isTrue,
    );
    await tester.scrollUntilVisible(find.text('1. Второе озеро'), 200);
    await tester.pumpAndSettle();
    if (const bool.fromEnvironment('RANKING_VISUAL_HOLD')) {
      debugPrint('Ranking visual ready');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 30)),
      );
    }
    final button = find.byKey(const ValueKey('ranking-request-2026-12-02'));
    await tester.scrollUntilVisible(button, 200);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      adapter.requests.where((request) => request.method == 'POST'),
      hasLength(1),
    );
    expect(find.text('Запрос не выполнен; квота не списана.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
