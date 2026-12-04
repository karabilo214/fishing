import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_stage.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() => fishingPhotoStageWidgetTests();

void fishingPhotoStageWidgetTests() {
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
    await tester.tap(find.byKey(const ValueKey('fishing-grid-help')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
