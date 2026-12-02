import 'dart:ui' as ui;

import 'package:fishtactix/app/splash_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native GIF playback stops when local startup completes', (
    tester,
  ) async {
    for (final variant in SplashArtwork.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 240,
              height: 240 / variant.aspectRatio,
              child: const SplashScreen(),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump();
      final first = tester.widget<RawImage>(find.byType(RawImage)).image!;
      final firstPixels = await _pixels(tester, first);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 450)),
      );
      await tester.pump();
      final next = tester.widget<RawImage>(find.byType(RawImage)).image!;
      expect(await _pixels(tester, next), isNot(orderedEquals(firstPixels)));

      // A ready session replaces the splash immediately, mid-animation.
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Ready offline'))),
      );
      await tester.pump();
      expect(find.text('Ready offline'), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
}

Future<List<int>> _pixels(WidgetTester tester, ui.Image image) async {
  final data = await tester.runAsync(image.toByteData);
  return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}
