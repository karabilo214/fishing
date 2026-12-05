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
    this.depthOverlay,
    this.photoSettings,
    super.key,
  });

  final Widget? photo;
  final double photoAspectRatio;
  final Widget? castingOverlay;
  final Widget? depthOverlay;
  final Widget? photoSettings;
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
            Stack(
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
                            if (photo case final image?)
                              RepaintBoundary(child: image),
                            if (showGrid)
                              const IgnorePointer(
                                key: ValueKey('fishing-photo-grid'),
                                child: _FrameGrid(),
                              ),
                            if (depthOverlay != null)
                              IgnorePointer(
                                key: const ValueKey('fishing-photo-depth'),
                                child: depthOverlay,
                              ),
                            if (castingOverlay != null)
                              KeyedSubtree(
                                key: const ValueKey('fishing-photo-casting'),
                                child: castingOverlay!,
                              ),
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
                        IconButton.filled(
                          key: const ValueKey('fishing-place-camera'),
                          onPressed: onCapture,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(56, 56),
                          ),
                          icon: const Icon(Icons.camera_alt_outlined),
                          tooltip: captureLabel,
                        ),
                      ],
                    ),
                  ),
                if (photoSettings != null)
                  Positioned(top: 12, right: 4, child: photoSettings!),
              ],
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
                  _StageControl(
                    key: const ValueKey('fishing-place-grid'),
                    label: gridLabel,
                    icon: showGrid ? Icons.grid_on : Icons.grid_off,
                    onPressed: hasPhoto ? onGrid : null,
                  ),
                  _StageControl(
                    key: const ValueKey('fishing-place-depths'),
                    label: depthLabel,
                    icon: depthOverlay == null
                        ? Icons.layers_outlined
                        : Icons.layers,
                    selected: depthOverlay != null,
                    onPressed: onDepth,
                  ),
                  _StageControl(
                    key: const ValueKey('fishing-place-more'),
                    label: moreLabel,
                    showLabel: true,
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
    this.selected,
    this.showLabel = false,
    super.key,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool? selected;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = selected == true
        ? colors.primaryContainer
        : colors.surface.withValues(alpha: 0.82);
    if (showLabel) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          backgroundColor: background,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label),
      );
    }
    return Semantics(
      selected: selected,
      child: IconButton.outlined(
        tooltip: label,
        style: IconButton.styleFrom(
          backgroundColor: background,
          foregroundColor: colors.onSurface,
          disabledForegroundColor: colors.onSurface.withValues(alpha: .38),
          minimumSize: const Size(48, 48),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
      ),
    );
  }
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
