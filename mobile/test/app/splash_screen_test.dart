import 'dart:ui' as ui;

import 'package:fishtactix/app/splash_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'completion waits one whole cycle after the first visible frame',
    (tester) async {
      var completed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 300,
              child: SplashScreen(onAnimationComplete: () => completed++),
            ),
          ),
        ),
      );
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
        if (tester.widget<RawImage>(find.byType(RawImage)).image != null) break;
      }
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1300));
      expect(completed, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(completed, 1);
      await tester.pump(const Duration(seconds: 3));
      expect(completed, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final entry in <Size, SplashArtwork>{
    const Size(360, 800): SplashArtwork.tall,
    const Size(600, 720): SplashArtwork.portrait,
    const Size(720, 720): SplashArtwork.square,
    const Size(960, 540): SplashArtwork.square,
  }.entries) {
    testWidgets('fits artwork to ${entry.key} without cropping', (
      tester,
    ) async {
      tester.view.physicalSize = entry.key;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

      final image = tester.widget<Image>(find.byType(Image));
      expect(
        (image.image as AssetImage).assetName,
        entry.value.asset(still: false),
      );
      expect(image.fit, BoxFit.contain);
      expect(image.excludeFromSemantics, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('reduced motion uses a static supplied logo frame', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: SplashScreen(),
        ),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, endsWith('_still.png'));
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'all bundled animations and reduced-motion frames decode offline',
    () async {
      for (final variant in SplashArtwork.values) {
        for (final still in [false, true]) {
          final bytes = await rootBundle.load(variant.asset(still: still));
          final codec = await ui.instantiateImageCodec(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          );
          expect(codec.frameCount, still ? 1 : greaterThan(1));
          final frame = await codec.getNextFrame();
          expect(
            frame.image.width / frame.image.height,
            closeTo(variant.aspectRatio, .001),
          );
          frame.image.dispose();
          codec.dispose();
        }
      }
    },
  );
}
