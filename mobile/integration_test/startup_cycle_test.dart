import 'package:fishtactix/app/splash_screen.dart';
import 'package:fishtactix/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ordinary startup shows a complete cycle before navigation', (
    tester,
  ) async {
    await app.main();
    await tester.pump();
    final deadline = Stopwatch()..start();
    RawImage? frame;
    while (deadline.elapsed < const Duration(seconds: 10)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      final images = find.descendant(
        of: find.byType(SplashScreen),
        matching: find.byType(RawImage),
      );
      if (images.evaluate().isNotEmpty) {
        frame = tester.widget<RawImage>(images);
        if (frame.image != null) break;
      }
    }
    expect(frame?.image, isNotNull);
    final image = tester.widget<Image>(
      find.descendant(
        of: find.byType(SplashScreen),
        matching: find.byType(Image),
      ),
    );
    final asset = (image.image as AssetImage).assetName;
    final variant = SplashArtwork.values.singleWhere(
      (variant) => variant.asset(still: false) == asset,
    );
    final visible = Stopwatch()..start();
    while (find.byType(SplashScreen).evaluate().isNotEmpty &&
        visible.elapsed < const Duration(seconds: 10)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.byType(SplashScreen), findsNothing);
    expect(
      visible.elapsedMilliseconds,
      greaterThanOrEqualTo(variant.duration.inMilliseconds - 100),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
