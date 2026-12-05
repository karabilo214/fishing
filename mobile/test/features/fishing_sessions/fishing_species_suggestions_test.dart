import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/presentation/activity_gauge.dart';
import 'package:fishtactix/features/bite_index/presentation/bite_index_label.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_place_photo_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_screen.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_species_suggestions.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/species/presentation/species_portrait.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';

const _sessionId = '10000000-0000-4000-8000-000000000001';
const _fish = [
  'Esox lucius',
  'Perca fluviatilis',
  'Rutilus rutilus',
  'Abramis brama',
  'Tinca tinca',
];
const _scores = [85.0, 73.0, 55.0, 38.0, 10.0];

FishingSpeciesSuggestion _item(String name, double? index) =>
    FishingSpeciesSuggestion(
      scientificName: name,
      assessment: HybridAssessment(
        index: index,
        scores: const {},
        branchIndices: const {},
        known: const [],
        missing: const [],
        outside: const [],
      ),
    );
FishingSpeciesSuggestions _five({bool regional = false}) =>
    FishingSpeciesSuggestions(
      assessedAt: DateTime.utc(2026, 12, 3),
      waterbodyId: 'synthetic-body',
      regional: regional,
      contextName: 'Synthetic basin',
      items: [
        for (var i = 0; i < _fish.length; i++) _item(_fish[i], _scores[i]),
      ],
    );

void main() => fishingSuggestedSpeciesWidgetTests();

void fishingSuggestedSpeciesWidgetTests() {
  late AppDatabase db;
  late FakeAdapter http;
  late ProviderContainer container;
  var access = const MediaOwnerContext(
    ownerId: 'guest',
    cloudAllowed: false,
    sessionEpoch: 1,
  );
  FishingSpeciesSuggestions? result;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    http = FakeAdapter();
    access = const MediaOwnerContext(
      ownerId: 'guest',
      cloudAllowed: false,
      sessionEpoch: 1,
    );
    result = _five();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(
          ApiClient(Dio()..httpClientAdapter = http),
        ),
        mediaOwnerContextProvider.overrideWith((ref) => access),
        hybridBundleProvider.overrideWith(
          (ref) async => HybridBundle(
            '{"format":"experimental-hybrid-mobile/v1","experimental":true,"models":[]}',
          ),
        ),
        fishingSpeciesSuggestionsProvider.overrideWith(
          (ref, key) => Stream.value(result),
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    double scale = 1,
    Widget? child,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: locale,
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
          home:
              child ??
              const Scaffold(
                body: SingleChildScrollView(
                  child: FishingSpeciesSuggestionsPanel(
                    owner: 'guest',
                    sessionId: _sessionId,
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final locale in AppLocalizations.supportedLocales) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('${locale.languageCode} top five fit 320px at $scale text', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(320, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        result = _five(regional: true);
        await mount(tester, locale: locale, scale: scale);
        final l = await AppLocalizations.delegate.load(locale);
        for (final name in [
          l.activityPike,
          l.activityPerch,
          l.activityRoach,
          l.activityBream,
          l.activityTench,
        ]) {
          expect(find.text(name), findsOneWidget);
        }
        expect(find.text(l.fishingSuggestedTitle), findsOneWidget);
        expect(find.byType(ActivitySpeciesRow), findsNWidgets(5));
        for (final row in find.byType(ActivitySpeciesRow).evaluate()) {
          final box = tester.widget<Container>(
            find
                .descendant(
                  of: find.byWidget(row.widget),
                  matching: find.byType(Container),
                )
                .first,
          );
          expect((box.decoration! as BoxDecoration).border, isNotNull);
        }
        expect(find.text(l.fishingSuggestedRegional), findsOneWidget);
        expect(
          tester.widget<Text>(find.text(l.fishingSuggestedRegional)).maxLines,
          1,
        );
        expect(find.text('Synthetic basin'), findsNothing);
        final gauges = tester
            .widgetList<ActivityGauge>(find.byType(ActivityGauge))
            .toList();
        expect(gauges.map((gauge) => gauge.index), _scores);
        expect(
          gauges.every(
            (gauge) =>
                !gauge.showPercent && gauge.continuousColor && gauge.size == 36,
          ),
          isTrue,
        );
        expect(find.byType(SpeciesPortrait), findsNWidgets(5));
        expect(find.textContaining('%'), findsNothing);
        for (var i = 1; i < _fish.length; i++) {
          expect(
            tester
                .getTopLeft(
                  find.byKey(ValueKey('fishing-suggested-${_fish[i]}')),
                )
                .dy,
            greaterThan(
              tester
                  .getTopLeft(
                    find.byKey(ValueKey('fishing-suggested-${_fish[i - 1]}')),
                  )
                  .dy,
            ),
          );
        }
        expect(http.requests, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'unknown context has a quiet placeholder, no made-up fish or score',
    (tester) async {
      result = FishingSpeciesSuggestions(
        assessedAt: DateTime.utc(2026, 12, 3),
        items: [],
        unavailableReason: 'waterbody_unknown',
      );
      await mount(tester);
      final l = await AppLocalizations.delegate.load(const Locale('en'));
      expect(find.text(l.fishingSuggestedChooseWaterbody), findsOneWidget);
      expect(find.byType(ActivityGauge), findsNothing);
      expect(find.byType(SpeciesPortrait), findsNothing);
      expect(http.requests, isEmpty);
    },
  );

  testWidgets('unavailable projection never asks to reselect a waterbody', (
    tester,
  ) async {
    result = null;
    await mount(tester);
    final l = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l.fishingSuggestedChooseWaterbody), findsNothing);
    expect(find.text(l.fishingSuggestedUnavailable), findsOneWidget);
    expect(http.requests, isEmpty);
  });

  for (final rankedCount in [0, 2, 5]) {
    testWidgets('shows at most five species with $rankedCount ranked', (
      tester,
    ) async {
      const sixth = 'Sander lucioperca';
      result = rankedCount == 0
          ? null
          : FishingSpeciesSuggestions(
              assessedAt: DateTime.utc(2026, 12, 3),
              waterbodyId: 'resolved',
              regional: true,
              items: _five().items.take(rankedCount).toList(),
            );
      final scope = ProviderContainer(
        parent: container,
        overrides: [
          waterbodyFishProvider('resolved').overrideWith(
            (ref) => Stream.value(
              WaterbodyFishFacts(
                species: const [],
                status: 'unknown',
                at: DateTime.utc(2026, 12, 3),
                basinSpecies: [
                  for (final name in [..._fish, sixth]) LocalFish(name),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(scope.dispose);
      await mount(
        tester,
        child: UncontrolledProviderScope(
          container: scope,
          child: const FishingSpeciesSuggestionsPanel(
            owner: 'guest',
            sessionId: _sessionId,
            waterbodyId: 'resolved',
          ),
        ),
      );
      final l = await AppLocalizations.delegate.load(const Locale('en'));
      for (final name in _fish) {
        expect(find.byKey(ValueKey('fishing-suggested-$name')), findsOneWidget);
      }
      expect(
        find.byKey(const ValueKey('fishing-suggested-$sixth')),
        findsNothing,
      );
      expect(find.text(l.fishingSuggestedRegional), findsOneWidget);
      expect(find.byType(ActivityGauge), findsNWidgets(rankedCount));
      expect(http.requests, isEmpty);
    });
  }

  testWidgets(
    'only known finite scores are shown, fewer than five stays fewer',
    (tester) async {
      result = FishingSpeciesSuggestions(
        assessedAt: DateTime.utc(2026, 12, 3),
        waterbodyId: 'body',
        items: [
          _item('Esox lucius', 47),
          _item('Perca fluviatilis', null),
          _item('Rutilus rutilus', double.nan),
        ],
      );
      await mount(tester);
      expect(find.byType(ActivityGauge), findsOneWidget);
      expect(
        tester.widget<ActivityGauge>(find.byType(ActivityGauge)).index,
        47,
      );
      expect(find.text('Perch'), findsNothing);
      expect(find.text('Roach'), findsNothing);
      expect(http.requests, isEmpty);
    },
  );

  testWidgets(
    'owner change and same-owner new epoch cannot reveal old suggestions',
    (tester) async {
      await mount(tester);
      expect(find.text('Pike'), findsOneWidget);
      access = const MediaOwnerContext(
        ownerId: 'another-owner',
        cloudAllowed: true,
        sessionEpoch: 2,
      );
      container.invalidate(mediaOwnerContextProvider);
      await tester.pumpAndSettle();
      expect(find.text('Pike'), findsNothing);
      expect(find.byType(ActivityGauge), findsNothing);
      access = const MediaOwnerContext(
        ownerId: 'guest',
        cloudAllowed: false,
        sessionEpoch: 3,
      );
      container.invalidate(mediaOwnerContextProvider);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('fishing-suggested-species')),
        findsNothing,
      );
      expect(http.requests, isEmpty);
    },
  );

  testWidgets(
    'photo screen keeps all compact actions including Finish above suggestions',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.utc(2026, 12, 3);
      final session = FishingSession(
        id: _sessionId,
        ownerId: 'guest',
        version: 1,
        startedAt: now,
        input: FishingStartInput(placeName: 'Synthetic place'),
        initialSnapshot: FishingInitialSnapshot(
          capturedAt: now,
          sections: {
            for (final key in FishingInitialSnapshot.keys)
              key: FishingConditionSnapshot(
                status: 'no_data',
                reason: 'not_cached',
              ),
          },
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: ProviderScope(
            overrides: [
              activeFishingSessionProvider.overrideWith(
                (ref, owner) => Stream.value(session),
              ),
              fishingPlacePhotosProvider.overrideWith(
                (ref, key) => Stream.value([]),
              ),
              fishingSessionActivityProvider.overrideWith(
                (ref, key) => Stream.value(null),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: const FishingPhotoScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('fishing-suggested-species'));
      for (final key in [
        'fishing-event-catch',
        'fishing-event-bite',
        'fishing-event-bait',
        'fishing-complete',
      ]) {
        expect(
          tester.getBottomLeft(find.byKey(ValueKey(key))).dy,
          lessThan(tester.getTopLeft(panel).dy),
        );
      }
      expect(
        tester
            .getSize(find.byKey(const ValueKey('fishing-event-catch')))
            .height,
        greaterThanOrEqualTo(72),
      );
      expect(http.requests, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
