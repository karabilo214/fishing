import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_activity_provider.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/home/data/suggestions_repository.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/home/presentation/home_screen.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/species/presentation/species_portrait.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/features/weather/presentation/weather_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class HomeUiWeather extends WeatherController {
  @override
  WeatherStatus build() => const WeatherStatus(
    access: LocationAccess.granted,
    positionUnavailable: true,
  );
  @override
  Future<void> start() async {}
  @override
  Future<void> refresh({bool force = false}) async {}
}

SuggestedWaterbody sampleWater(String? kind) => SuggestedWaterbody(
  id: 'synthetic-${kind ?? 'unknown'}',
  name: null,
  kind: kind,
  areaM2: null,
  latitude: null,
  longitude: null,
  distanceM: 100,
  favorite: false,
);

void main() {
  late AppDatabase db;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());
  Future<ProviderContainer> mount(
    WidgetTester tester, {
    String language = 'en',
    double scale = 1,
    Widget? child,
    List<SuggestedWaterbody>? waters,
    double index = 72,
    Map<String, double> indices = const {},
    bool dark = false,
    bool highContrast = false,
  }) async {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        weatherControllerProvider.overrideWith(HomeUiWeather.new),
        weatherFactsProvider.overrideWith((ref) => Stream.value(null)),
        suggestionsProvider.overrideWith(
          (ref) => Stream.value(waters ?? [sampleWater('lake')]),
        ),
        recommendationOwnerProvider.overrideWithValue(null),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
        hybridBundleProvider.overrideWith(
          (ref) async => HybridBundle(
            '{"format":"experimental-hybrid-mobile/v1","experimental":true}',
          ),
        ),
        waterbodyActivityProvider.overrideWith(
          (ref, place) => WaterbodyActivity(
            species: 'Esox lucius',
            index: indices[place.id] ?? index,
            regional: true,
            geographyScope: 'basin_context',
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: highContrast
              ? dark
                    ? AppTheme.highContrastDark()
                    : AppTheme.highContrastLight()
              : dark
              ? AppTheme.dark()
              : AppTheme.light(),
          locale: Locale(language),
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
          home: child ?? const HomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> unmount(WidgetTester tester, ProviderContainer container) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pumpAndSettle();
  }

  testWidgets('the eleventh nearest can lead a list of ten cards', (
    tester,
  ) async {
    final waters = [
      for (var i = 1; i <= 30; i++)
        SuggestedWaterbody(
          id: 'lake-$i',
          name: 'Lake $i',
          kind: 'lake',
          areaM2: null,
          latitude: null,
          longitude: null,
          distanceM: i * 100,
          favorite: false,
        ),
    ];
    final container = await mount(
      tester,
      waters: waters,
      indices: {'lake-11': 80},
    );
    try {
      expect(find.byKey(const ValueKey('offered-lake-11')), findsOneWidget);
      expect(find.text('We suggest'), findsOneWidget);
      final carousel = find.byType(PageView);
      await tester.scrollUntilVisible(
        carousel,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester.widget<PageView>(carousel).childrenDelegate.estimatedChildCount,
        9,
      );
    } finally {
      await unmount(tester, container);
    }
  });

  testWidgets(
    'home preview is numeric, shows prominent fish and no basin subtitle',
    (tester) async {
      final container = await mount(
        tester,
        child: const Scaffold(body: HomeActivityIndex(waterbodyId: 'example')),
      );
      try {
        expect(find.text('72'), findsOneWidget);
        expect(find.textContaining('%'), findsNothing);
        expect(find.textContaining('Known in the basin'), findsNothing);
        expect(find.byType(SpeciesPortrait), findsOneWidget);
        final name = tester.widget<Text>(find.text('Pike'));
        expect(name.style!.fontSize, greaterThanOrEqualTo(16));
      } finally {
        await unmount(tester, container);
      }
    },
  );

  testWidgets('home index colour changes continuously from red to green', (
    tester,
  ) async {
    final colours = <Color>[];
    for (final value in [20.0, 21.0, 50.0, 80.0]) {
      final container = await mount(
        tester,
        index: value,
        child: const Scaffold(body: HomeActivityIndex(waterbodyId: 'example')),
      );
      try {
        final gauge = tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );
        final palette = AppTheme.light().extension<AppColors>()!;
        expect(
          gauge.color,
          Color.lerp(palette.danger, palette.success, value / 100),
        );
        colours.add(gauge.color!);
      } finally {
        await unmount(tester, container);
      }
    }
    expect(colours.toSet(), hasLength(4));
  });

  testWidgets('logo has no light theme plate on a dark app bar', (
    tester,
  ) async {
    final container = await mount(tester, dark: true);
    try {
      final brand = find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/branding/fishtactix_logo_horizontal.png',
      );
      expect(brand, findsOneWidget);
      expect(Theme.of(tester.element(brand)).brightness, Brightness.dark);
      final image = tester.widget<Image>(brand);
      final scheme = Theme.of(tester.element(brand)).colorScheme;
      expect(image.color, scheme.onSurface);
      expect(image.height, 40);
      final foreground = image.color!.computeLuminance();
      final background = scheme.surface.computeLuminance();
      expect((foreground + 0.05) / (background + 0.05), greaterThan(4.5));
      expect(
        tester
            .widgetList<DecoratedBox>(
              find.ancestor(of: brand, matching: find.byType(DecoratedBox)),
            )
            .where(
              (box) =>
                  box.decoration is BoxDecoration &&
                  (box.decoration as BoxDecoration).color == Colors.white,
            ),
        isEmpty,
      );
    } finally {
      await unmount(tester, container);
    }
  });

  final labels = <String, List<String>>{
    'en': ['Lake nearby', 'River nearby', 'Waterbody nearby'],
    'ru': ['Озеро рядом', 'Река рядом', 'Водоём рядом'],
    'uk': ['Озеро поруч', 'Річка поруч', 'Водойма поруч'],
    'de': ['See in der Nähe', 'Fluss in der Nähe', 'Gewässer in der Nähe'],
  };
  for (final locale in labels.entries) {
    for (final (position, kind) in <String?>['lake', 'river', null].indexed) {
      testWidgets(
        '${locale.key} unnamed ${kind ?? 'unknown'} uses factual nearby label',
        (tester) async {
          tester.view.physicalSize = const Size(800, 1400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final container = await mount(
            tester,
            language: locale.key,
            waters: [sampleWater(kind)],
          );
          try {
            final l = await AppLocalizations.delegate.load(Locale(locale.key));
            expect(find.text(locale.value[position]), findsOneWidget);
            expect(find.text(l.recRankingFallback), findsNothing);
            expect(find.textContaining(l.activityBasinCandidate), findsNothing);
            expect(
              tester.getTopLeft(find.text(l.recTitle)).dy,
              lessThan(tester.getTopLeft(find.text(l.homeWhereToFish)).dy),
            );
            final brand = find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  widget.image is AssetImage &&
                  (widget.image as AssetImage).assetName ==
                      'assets/branding/fishtactix_logo_horizontal.png',
            );
            expect(brand, findsOneWidget);
            expect(tester.takeException(), isNull);
          } finally {
            await unmount(tester, container);
          }
        },
      );
    }
    testWidgets('${locale.key} home fits narrow 2x text', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(
        tester,
        language: locale.key,
        scale: 2,
        waters: [sampleWater('lake'), sampleWater('river'), sampleWater(null)],
      );
      try {
        final l = await AppLocalizations.delegate.load(Locale(locale.key));
        await tester.scrollUntilVisible(
          find.text(l.homeWhereToFish),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      } finally {
        await unmount(tester, container);
      }
    });
  }

  testWidgets('location notice stays gentle and readable '
      'in dark, light and high contrast', (tester) async {
    for (final (dark, highContrast) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      final container = await mount(
        tester,
        dark: dark,
        highContrast: highContrast,
        child: const Scaffold(
          body: WeatherNotice(
            icon: Icons.location_off,
            text: 'Synthetic location notice',
          ),
        ),
      );
      try {
        final context = tester.element(find.text('Synthetic location notice'));
        final scheme = Theme.of(context).colorScheme;
        final boxes = tester.widgetList<DecoratedBox>(
          find.byType(DecoratedBox),
        );
        final notice = boxes
            .where(
              (box) =>
                  box.decoration is BoxDecoration &&
                  (box.decoration as BoxDecoration).border is Border,
            )
            .first;
        final decoration = notice.decoration as BoxDecoration;
        expect(
          (decoration.border! as Border).top.color,
          scheme.secondaryContainer,
        );
        expect(decoration.color, isNot(scheme.secondaryContainer));
        expect(
          tester
              .widget<Text>(find.text('Synthetic location notice'))
              .style!
              .color,
          scheme.onSurface,
        );
      } finally {
        await unmount(tester, container);
      }
    }
  });
  testWidgets('critical messages keep emphasis and live announcements', (
    tester,
  ) async {
    final accent = AppTheme.dark().extension<AppColors>()!.warning;
    final container = await mount(
      tester,
      dark: true,
      child: Scaffold(
        body: InformationNotice(
          text: 'Synthetic critical notice',
          accent: accent,
          critical: true,
        ),
      ),
    );
    try {
      final text = tester.widget<Text>(find.text('Synthetic critical notice'));
      expect(text.style!.fontWeight, FontWeight.w600);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      final semantics = find
          .descendant(
            of: find.byType(InformationNotice),
            matching: find.byType(Semantics),
          )
          .first;
      expect(tester.widget<Semantics>(semantics).properties.liveRegion, isTrue);
    } finally {
      await unmount(tester, container);
    }
  });
}
