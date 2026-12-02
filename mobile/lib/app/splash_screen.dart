import 'package:material_ui/material_ui.dart';

/// Local artwork shown only while the session is read (no delay, AC-001).
class SplashScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
    body: LayoutBuilder(
      builder: (context, constraints) {
        final ratio = constraints.maxWidth / constraints.maxHeight;
        final variant = SplashArtwork.values.reduce(
          (a, b) =>
              (a.aspectRatio - ratio).abs() <= (b.aspectRatio - ratio).abs()
              ? a
              : b,
        );
        final still =
            MediaQuery.disableAnimationsOf(context) ||
            !TickerMode.valuesOf(context).enabled;

        return Center(
          child: Image.asset(
            variant.asset(still: still),
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        );
      },
    ),
  );
}

/// These are different compositions, not interchangeable density variants.
enum SplashArtwork {
  tall(276 / 463),
  portrait(466 / 553),
  square(1);

  new(this.aspectRatio);

  final double aspectRatio;

  String asset({required bool still}) =>
      'assets/branding/splash_$name${still ? '_still.png' : '.gif'}';
}
