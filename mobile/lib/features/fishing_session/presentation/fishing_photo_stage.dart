import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A frame-relative grid. It carries no geographic or depth information.
class FishingPhotoStage extends StatelessWidget {
  const new({
    required this.photo,
    required this.hasPhoto,
    required this.showGrid,
    required this.title,
    required this.captureLabel,
    required this.gridLabel,
    required this.depthLabel,
    required this.moreLabel,
    required this.onCapture,
    required this.onGrid,
    required this.onDepth,
    required this.onMore,
    this.photoAspectRatio = 1,
    this.castingOverlay,
    super.key,
  });

  final Widget? photo;
  final double photoAspectRatio;
  final Widget? castingOverlay;
  final bool hasPhoto;
  final bool showGrid;
  final String title;
  final String captureLabel;
  final String gridLabel;
  final String depthLabel;
  final String moreLabel;
  final VoidCallback? onCapture;
  final VoidCallback? onGrid;
  final VoidCallback? onDepth;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scaled = MediaQuery.textScalerOf(context).scale(1);
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: ColoredBox(
        color: Color.alphaBlend(
          colors.primary.withValues(alpha: .08),
          colors.surface,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasPhoto)
              SizedBox(
                height: scaled > 1.5 ? 480 : 360,
                child: Center(
                  child: AspectRatio(
                    aspectRatio: photoAspectRatio,
                    child: Stack(
                      key: const ValueKey('fishing-photo-frame'),
                      fit: StackFit.expand,
                      children: [
                        ?photo,
                        if (showGrid) const IgnorePointer(child: _FrameGrid()),
                        if (castingOverlay != null)
                          IgnorePointer(child: castingOverlay),
                      ],
                    ),
                  ),
                ),
              )
            else
              Container(
                constraints: const BoxConstraints(minHeight: 360),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colors.surface,
                      Color.alphaBlend(
                        colors.primary.withValues(alpha: .12),
                        colors.surface,
                      ),
                    ],
                  ),
                ),
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 16,
                  children: [
                    Icon(
                      Icons.add_a_photo_outlined,
                      size: 64,
                      color: colors.onSurface,
                    ),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: colors.onSurface),
                    ),
                    FilledButton.icon(
                      key: const ValueKey('fishing-place-camera'),
                      onPressed: onCapture,
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: Text(captureLabel, textAlign: TextAlign.center),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (photo != null)
                    _StageControl(
                      key: const ValueKey('fishing-place-camera'),
                      label: captureLabel,
                      icon: Icons.camera_alt_outlined,
                      onPressed: onCapture,
                    ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _StageControl(
                        label: gridLabel,
                        icon: showGrid ? Icons.grid_on : Icons.grid_off,
                        onPressed: hasPhoto ? onGrid : null,
                      ),
                      ExplanationButton(
                        key: const ValueKey('fishing-grid-help'),
                        title: gridLabel,
                        message: AppLocalizations.of(context)
                            .fishingStageGridNotice,
                      ),
                    ],
                  ),
                  _StageControl(
                    key: const ValueKey('fishing-place-depths'),
                    label: depthLabel,
                    icon: Icons.layers_outlined,
                    onPressed: onDepth,
                  ),
                  _StageControl(
                    key: const ValueKey('fishing-place-more'),
                    label: moreLabel,
                    icon: Icons.more_horiz,
                    onPressed: onMore,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StageControl extends StatelessWidget {
  const new({
    required this.label,
    required this.icon,
    required this.onPressed,
    super.key,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.surface
          .withValues(alpha: 0.82),
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    onPressed: onPressed,
    icon: Icon(icon, size: 20),
    label: Text(label),
  );
}

class _FrameGrid extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (var row = 0; row < 3; row++)
          Expanded(
            child: Row(
              children: [
                for (var column = 0; column < 3; column++)
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: colors.onSurface.withValues(alpha: 0.65),
                          width: 0.5,
                        ),
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Container(
                          margin: const EdgeInsets.all(8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${String.fromCharCode(65 + column)}${row + 1}',
                            style: TextStyle(color: colors.onSurface),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
