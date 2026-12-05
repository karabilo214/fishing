import 'package:material_ui/material_ui.dart';

/// The fish mark of the UI kit, tinted to the text colour.
class FishIcon extends StatelessWidget {
  const new({this.size = 24, this.color, super.key});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/fish/fish.png',
    width: size,
    height: size * 20 / 38,
    color: color ?? IconTheme.of(context).color,
    excludeFromSemantics: true,
  );
}
