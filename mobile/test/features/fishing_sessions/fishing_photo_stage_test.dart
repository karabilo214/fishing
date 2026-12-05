import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_casting_overlay.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_stage.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() => fishingPhotoStageWidgetTests();

void fishingPhotoStageWidgetTests() {
  testWidgets('shows two casting points at the supported frame locations', (
    tester,
  ) async {
    final answer = PlacePhotoAnswer(
      findings: [],
      advice: [],
      missing: [],
      warnings: [],
      checkedAt: DateTime.utc(2026, 12, 5),
      status: 'ok',
      framePriorities: const {
        'A1': CastingPriority.low,
        'A2': CastingPriority.high,
        'B1': CastingPriority.high,
        'C2': CastingPriority.medium,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Center(
          child: SizedBox.square(
            dimension: 300,
            child: FishingCastingOverlay(answer: answer),
          ),
        ),
      ),
    );
    final frame = tester.getTopLeft(find.byType(FishingCastingOverlay));
    expect(
      tester.getCenter(
        find.byKey(const ValueKey('fishing-casting-recommended')),
      ),
      frame + const Offset(50, 150),
    );
    expect(
      tester.getCenter(
        find.byKey(const ValueKey('fishing-casting-alternative')),
      ),
      frame + const Offset(250, 150),
    );
  });

  testWidgets('keeps both bank-adjacent casting markers on visible water', (
    tester,
  ) async {
    final answer = PlacePhotoAnswer(
      findings: [],
      advice: [],
      missing: [],
      warnings: [],
      checkedAt: DateTime.utc(2026, 12, 5),
      status: 'ok',
      framePriorities: const {
        'A1': CastingPriority.high,
        'A2': CastingPriority.medium,
      },
      frameReasons: const {
        'A1': 'Start where open water meets the reeds.',
        'A2': 'Try the deeper side of the same cover.',
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 270,
                height: 360,
                child: FishingCastingOverlay(
                  answer: answer,
                  visibleWater: const [
                    (x: .50, y: .36),
                    (x: .99, y: .36),
                    (x: .99, y: .99),
                    (x: .46, y: .99),
                    (x: .39, y: .47),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byType(FishingCastingOverlay));
    final primary = tester.getCenter(
      find.byKey(const ValueKey('fishing-casting-recommended')),
    );
    final backup = tester.getCenter(
      find.byKey(const ValueKey('fishing-casting-alternative')),
    );
    for (final point in [primary - origin, backup - origin]) {
      expect(point.dx, greaterThan(.39 * 270 + 10));
      expect(point.dy, greaterThan(.36 * 360 + 10));
    }
    expect((primary - backup).distance, greaterThanOrEqualTo(34));
    await tester.tapAt(primary);
    await tester.pumpAndSettle();
    expect(
      find.text('Start where open water meets the reeds.'),
      findsOneWidget,
    );
    expect(find.text('Try the deeper side of the same cover.'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tapAt(backup);
    await tester.pumpAndSettle();
    expect(find.text('Try the deeper side of the same cover.'), findsOneWidget);
  });

  testWidgets(
    'uses the returned water point and opens its three tactic cards',
    (tester) async {
      const primary = CastingPointTactics(
        tackle: (title: 'Shallow crankbait', detail: 'It clears the cover.'),
        retrieve: (
          title: 'Pause near reeds',
          detail: 'Slow down after five casts.',
        ),
        depths: (
          title: 'Check the drop-off',
          detail: 'Work the water beside cover.',
        ),
        depthRange: (minM: 1, maxM: 3.5),
        framePoint: (x: .56, y: .59),
      );
      const dryPoint = CastingPointTactics(
        tackle: (
          title: 'Backup bait',
          detail: 'Try it only on the chosen spot.',
        ),
        retrieve: (title: 'Steady retrieve', detail: 'Hold the same pace.'),
        depths: (title: 'Probe the edge', detail: 'Check the bottom first.'),
        framePoint: (x: .2, y: .7),
      );
      final answer = PlacePhotoAnswer(
        findings: [],
        advice: [],
        missing: [],
        warnings: [],
        checkedAt: DateTime.utc(2026, 12, 5),
        status: 'ok',
        framePriorities: const {
          'B2': CastingPriority.high,
          'A3': CastingPriority.medium,
        },
        frameReasons: const {
          'B2': 'Water beside cover.',
          'A3': 'Alternate spot.',
        },
        frameTactics: const {'B2': primary, 'A3': dryPoint},
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: SizedBox.square(
                  dimension: 300,
                  child: FishingCastingOverlay(
                    answer: answer,
                    visibleWater: const [
                      (x: .40, y: .35),
                      (x: 1.0, y: .35),
                      (x: 1.0, y: 1.0),
                      (x: .40, y: 1.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final frame = find.byType(FishingCastingOverlay);
      final marker = find.byKey(const ValueKey('fishing-casting-recommended'));
      expect(find.text('Tap a point for advice'), findsOneWidget);
      expect(
        tester.getCenter(marker) - tester.getTopLeft(frame),
        const Offset(168, 177),
      );
      expect(
        find.byKey(const ValueKey('fishing-casting-alternative')),
        findsNothing,
      );
      await tester.tap(marker);
      await tester.pumpAndSettle();
      expect(find.text('Tackle'), findsOneWidget);
      expect(find.text('Retrieve'), findsOneWidget);
      expect(find.text('Depths'), findsOneWidget);
      expect(find.text('Shallow crankbait'), findsOneWidget);
      expect(find.text('Pause near reeds'), findsOneWidget);
      expect(
        find.textContaining('Check the drop-off (1\u00a0m–3.5\u00a0m)'),
        findsOneWidget,
      );
      expect(find.text('Backup bait'), findsNothing);
    },
  );

  for (final locale in AppLocalizations.supportedLocales) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'photo controls fit ${locale.languageCode} at text scale $scale',
        (tester) async {
          tester.view.physicalSize = const Size(320, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          var captures = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              locale: locale,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: Builder(
                      builder: (context) {
                        final l = AppLocalizations.of(context);
                        return FishingPhotoStage(
                          photo: null,
                          hasPhoto: false,
                          showGrid: true,
                          title: l.fishingPlaceTitle,
                          captureLabel: l.fishingPlaceCapture,
                          gridLabel: l.fishingStageGrid,
                          depthLabel: l.fishingDepths,
                          moreLabel: l.navMore,
                          onCapture: () => captures++,
                          onGrid: () {},
                          onDepth: null,
                          onMore: () {},
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.text('A1'), findsNothing);
          await tester.tap(find.byKey(const ValueKey('fishing-place-camera')));
          expect(captures, 1);
        },
      );
    }
  }

  for (final ratio in [1.0, 4 / 3, 3 / 4]) {
    testWidgets('grid follows complete photo bounds at aspect $ratio', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: FishingPhotoStage(
                photo: const ColoredBox(
                  key: ValueKey('synthetic-photo'),
                  color: Colors.teal,
                ),
                hasPhoto: true,
                photoAspectRatio: ratio,
                showGrid: true,
                title: 'Synthetic fixture',
                captureLabel: 'Camera',
                gridLabel: 'Grid',
                depthLabel: 'Depths',
                moreLabel: 'More',
                onCapture: () {},
                onGrid: () {},
                onDepth: null,
                onMore: () {},
              ),
            ),
          ),
        ),
      );
      final frame = tester.getRect(
        find.byKey(const ValueKey('fishing-photo-frame')),
      );
      expect(frame.width / frame.height, closeTo(ratio, 0.001));
      expect(
        tester.getRect(find.byKey(const ValueKey('synthetic-photo'))),
        frame,
      );
      final first = tester.getRect(find.text('A1'));
      final last = tester.getRect(find.text('C3'));
      expect(frame.contains(first.topLeft), isTrue);
      expect(frame.contains(last.bottomRight), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('frame grid labels do not invent geographic values', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: FishingPhotoStage(
              photo: const ColoredBox(color: Colors.teal),
              hasPhoto: true,
              showGrid: true,
              title: 'Place',
              captureLabel: 'Camera',
              gridLabel: 'Grid',
              depthLabel: 'Depths',
              moreLabel: 'More',
              onCapture: () {},
              onGrid: () {},
              onDepth: null,
              onMore: () {},
            ),
          ),
        ),
      ),
    );
    for (final column in ['A', 'B', 'C']) {
      for (var row = 1; row <= 3; row++) {
        expect(find.text('$column$row'), findsOneWidget);
      }
    }
    expect(find.textContaining(' m'), findsNothing);
    for (final label in ['Camera', 'Grid', 'Depths']) {
      expect(find.text(label), findsNothing);
      expect(find.byTooltip(label), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('fishing-grid-help')), findsNothing);
    await tester.longPress(find.byKey(const ValueKey('fishing-place-grid')));
    await tester.pumpAndSettle();
    expect(find.text('Grid'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
