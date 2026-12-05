import 'package:fishtactix/core/widgets/fish_icon.dart';
import 'package:fishtactix/features/species/data/species_photos.dart';
import 'package:material_ui/material_ui.dart';

class SpeciesPortrait extends StatelessWidget {
  const new({
    required this.scientificName,
    required this.iconSize,
    required this.width,
    required this.height,
    this.iconColor,
    super.key,
  });

  final String? scientificName;
  final double iconSize;
  final double width;
  final double height;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final fallback = FishIcon(size: iconSize, color: iconColor);
    if (scientificName == null) return fallback;
    final bundle = DefaultAssetBundle.of(context);
    return FutureBuilder<Map<String, SpeciesPhoto>>(
      future: SpeciesPhotos.load(bundle),
      builder: (context, snapshot) {
        final photo = snapshot.data?[scientificName];
        if (photo == null) return fallback;
        final pixelRatio = MediaQuery.devicePixelRatioOf(context);
        return Image.asset(
          photo.asset,
          key: ValueKey(photo.asset),
          bundle: bundle,
          width: width,
          height: height,
          fit: BoxFit.contain,
          cacheWidth: (width * pixelRatio).ceil(),
          excludeFromSemantics: true,
          frameBuilder: (context, image, frame, synchronous) =>
              synchronous || frame != null ? image : fallback,
          errorBuilder: (context, error, stackTrace) => fallback,
        );
      },
    );
  }
}
