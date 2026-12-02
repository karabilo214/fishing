import 'package:material_ui/material_ui.dart';

/// One visible local animation cycle, independent of network readiness.
class SplashScreen extends StatefulWidget {
  const new({this.onAnimationComplete, super.key});

  final VoidCallback? onAnimationComplete;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  var _started = false;
  var _completed = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _complete();
      });
  }

  void _complete() {
    if (_completed || !mounted) return;
    _completed = true;
    widget.onAnimationComplete?.call();
  }

  void _start(SplashArtwork variant, {required bool still}) {
    if (widget.onAnimationComplete == null || _completed) return;
    if (_started && !still) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _completed) return;
      if (still) {
        _progress.stop();
        _complete();
      } else {
        _progress
          ..duration = variant.duration
          ..forward();
      }
    });
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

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
            frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
              if (frame != null) _start(variant, still: still);
              return child;
            },
            errorBuilder: (context, error, stackTrace) {
              _start(variant, still: true);
              return const SizedBox.shrink();
            },
          ),
        );
      },
    ),
  );
}

/// These are different compositions, not interchangeable density variants.
enum SplashArtwork {
  tall(276 / 463, Duration(milliseconds: 1440)),
  portrait(466 / 553, Duration(milliseconds: 960)),
  square(1, Duration(milliseconds: 1350));

  new(this.aspectRatio, this.duration);

  final double aspectRatio;
  final Duration duration;

  String asset({required bool still}) =>
      'assets/branding/splash_$name${still ? '_still.png' : '.gif'}';
}
