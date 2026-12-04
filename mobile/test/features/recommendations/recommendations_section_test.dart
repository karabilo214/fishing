import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/recommendations/data/device_timezone.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendations_section.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';
import 'ranking_fixtures.dart';
import 'recommendation_fixtures.dart';

class FixedTimezone extends DeviceTimezone {
  const new();
  @override
  Future<String?> read() async => 'UTC';
}

const _waterbody = SuggestedWaterbody(
  id: testWaterbody,
  name: 'Test Lake',
  kind: 'lake',
  areaM2: null,
  latitude: null,
  longitude: null,
  distanceM: null,
  favorite: false,
);

class _DelayedPointAdapter extends FakeAdapter {
  final firstResponse = Completer<void>();
  bool waiting = false;
  bool _first = true;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (_first && options.path == '/recommendations') {
      _first = false;
      waiting = true;
      await firstResponse.future;
    }
    return await super.fetch(options, requestStream, cancelFuture);
  }
}

void main() {
  late AppDatabase db;
  late FakeAdapter adapter;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    adapter = FakeAdapter()
      ..on('GET', '/recommendations', (_) => json(200, {'data': null}))
      ..on('GET', '/recommendations/ranking', (_) => json(200, {'data': null}));
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': testOwner, 'email_verified': true}),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> show(
    WidgetTester tester, {
    bool guest = false,
    String language = 'en',
    double scale = 1,
    bool compare = false,
    ValueNotifier<RiverSection?>? selectedPoint,
    bool settle = true,
  }) async {
    final pointNotifier = selectedPoint ?? ValueNotifier<RiverSection?>(null);
    if (selectedPoint == null) addTearDown(pointNotifier.dispose);
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
          recommendationOwnerProvider.overrideWithValue(
            guest ? null : testOwner,
          ),
          deviceTimezoneProvider.overrideWithValue(const FixedTimezone()),
          recommendationClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 12, 2, 12),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: Locale(language),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: ValueListenableBuilder<RiverSection?>(
                  valueListenable: pointNotifier,
                  builder: (context, point, child) => RecommendationsSection(
                    selectedPoint: point,
                    waterbodies: [
                      _waterbody,
                      if (compare)
                        const SuggestedWaterbody(
                          id: otherWaterbody,
                          name: 'Other Lake',
                          kind: 'lake',
                          areaM2: null,
                          latitude: null,
                          longitude: null,
                          distanceM: null,
                          favorite: false,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  }

  testWidgets(
    'late response from the previous selected point stays out of the new card',
    (tester) async {
      final deferred = _DelayedPointAdapter();
      adapter = deferred
        ..on('GET', '/recommendations', (request) {
          final latitude =
              (request.queryParameters['selected_point'] as Map)['latitude'];
          final payload = delivery();
          final recommendation =
              payload['recommendation']! as Map<String, Object?>;
          (recommendation['recommendations']! as List<Map<String, Object?>>)
              .single['title'] = latitude == 61.123451
              ? 'Previous point recommendation'
              : 'Selected point recommendation';
          return json(200, {'data': payload});
        });
      final point = ValueNotifier<RiverSection?>((
        latitude: 61.123451,
        longitude: 24.123456,
      ));
      addTearDown(point.dispose);
      await show(tester, selectedPoint: point, settle: false);
      for (var i = 0; i < 10 && !deferred.waiting; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(deferred.waiting, isTrue);
      point.value = (latitude: 61.123452, longitude: 24.123456);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      deferred.firstResponse.complete();
      await tester.pumpAndSettle();
      expect(find.text('Selected point recommendation'), findsOneWidget);
      expect(find.text('Previous point recommendation'), findsNothing);
      expect(adapter.requests, hasLength(2));
      await close(tester);
    },
  );

  testWidgets(
    'a guest sees sign-in, no paid controls and no AI endpoint requests',
    (tester) async {
      await show(tester, guest: true);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Get analysis · 1 request'), findsNothing);
      expect(adapter.requests, isEmpty);
      await close(tester);
    },
  );

  testWidgets(
    'opens today and switches to tomorrow and seven local dates with GET only',
    (tester) async {
      await show(tester);
      expect(find.text('Today'), findsOneWidget);
      expect(adapter.requests.single.queryParameters['date'], '2026-12-02');
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      expect(adapter.requests.last.queryParameters['date'], '2026-12-03');
      await tester.tap(find.text('7 days'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.map((r) => r.queryParameters['date']).toSet(),
        containsAll([
          '2026-12-02',
          '2026-12-03',
          '2026-12-04',
          '2026-12-05',
          '2026-12-06',
          '2026-12-07',
          '2026-12-08',
        ]),
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      await close(tester);
    },
  );

  testWidgets('requires an explicit tap for analysis and shows cost '
      'and terminal unavailability', (tester) async {
    adapter.on(
      'POST',
      '/recommendations/generate',
      (_) => json(503, {
        'type': 'about:blank',
        'status': 503,
        'code': 'ai_provider_unavailable',
        'title': 'Unavailable',
      }),
    );
    await show(tester);
    expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    final button = find.text('Get analysis · 1 request');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    expect(find.text('AI analysis is currently unavailable.'), findsOneWidget);
    expect(
      find.text('The request failed; no quota was consumed.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    await close(tester);
  });

  testWidgets('renders model reasons with subjective confidence and '
      'an unconfirmed-legality warning', (tester) async {
    adapter.on(
      'GET',
      '/recommendations',
      (_) => json(200, {'data': delivery()}),
    );
    await show(tester);
    expect(find.text('Try a slower presentation'), findsOneWidget);
    expect(find.text('Subjective model assessment: 0.65/1'), findsOneWidget);
    expect(
      find.text('Fishing legality is unconfirmed. Check local rules.'),
      findsOneWidget,
    );
    expect(find.textContaining('65%'), findsNothing);
    await close(tester);
  });

  testWidgets('comparison starts only by tap and polls its own operation', (
    tester,
  ) async {
    adapter
      ..on(
        'POST',
        '/recommendations/ranking/generate',
        (_) => json(202, {'data': rankingOperation('pending')}),
      )
      ..on(
        'GET',
        '/operations/$testOperation',
        (_) => json(200, {'data': rankingOperation('succeeded')}),
      );
    await show(tester, compare: true);
    expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    final button = find.byKey(const ValueKey('ranking-request-2026-12-02'));
    await tester.scrollUntilVisible(button, 250);
    await tester.tap(button);
    await tester.pumpAndSettle();
    adapter.on(
      'GET',
      '/recommendations/ranking',
      (_) => json(200, {'data': rankingDelivery()}),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('1. Other Lake'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    expect(
      adapter.requests.firstWhere((r) => r.method == 'POST').path,
      '/recommendations/ranking/generate',
    );
    await close(tester);
  });

  testWidgets('week comparisons read seven days without automatic paid calls', (
    tester,
  ) async {
    await show(tester, compare: true);
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    final dates = adapter.requests
        .where((r) => r.path == '/recommendations/ranking')
        .map((r) => r.queryParameters['date'])
        .toSet();
    expect(dates, hasLength(7));
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    await close(tester);
  });

  for (final language in ['en', 'de', 'ru', 'uk']) {
    testWidgets(
      'fits large text in $language without overflow or automatic paid calls',
      (tester) async {
        adapter
          ..on(
            'GET',
            '/recommendations',
            (_) => json(200, {'data': delivery()}),
          )
          ..on(
            'GET',
            '/recommendations/ranking',
            (_) => json(200, {'data': rankingDelivery()}),
          );
        await show(tester, language: language, scale: 2, compare: true);
        expect(tester.takeException(), isNull);
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
        await close(tester);
      },
    );
  }
}
