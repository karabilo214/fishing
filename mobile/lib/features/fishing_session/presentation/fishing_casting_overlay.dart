import 'package:fishtactix/core/theme/app_palette.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_casting_tactics_dialog.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishingCastingOverlay extends StatelessWidget {
  const new({required this.answer, this.visibleWater = const [], super.key});
  final PlacePhotoAnswer answer;
  final List<FramePoint> visibleWater;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final zones = answer.prioritizedZones;
    final observed = answer.findings
        .where((finding) => finding.kind == 'observation')
        .expand((finding) => finding.cells)
        .toSet();
    final frames = answer.framePriorities.entries.where(
      (entry) =>
          visibleWater.isNotEmpty ||
          !answer.frameTactics.containsKey(entry.key) ||
          observed.contains(entry.key),
    );

    FramePoint zoneCenter(CastingPhotoZone zone) {
      final corners = zone.polygon;
      return (
        x: corners.map((p) => p.x).reduce((a, b) => a + b) / corners.length,
        y: corners.map((p) => p.y).reduce((a, b) => a + b) / corners.length,
      );
    }

    FramePoint frameCenter(String cell) => (
      x: (cell.codeUnitAt(0) - 'A'.codeUnitAt(0) + .5) / 3,
      y: (cell.codeUnitAt(1) - '1'.codeUnitAt(0) + .5) / 3,
    );

    final candidates = [
      if (answer.selectedZone case final selected?)
        (
          point: zoneCenter(selected),
          priority: CastingPriority.high,
          reason: answer.castingReasons[selected],
          tactics: answer.castingTactics[selected],
        ),
      for (final entry in zones)
        if (entry.zone != answer.selectedZone)
          (
            point: zoneCenter(entry.zone),
            priority: entry.priority,
            reason: answer.castingReasons[entry.zone],
            tactics: answer.castingTactics[entry.zone],
          ),
      for (final entry in frames)
        (
          point:
              answer.frameTactics[entry.key]?.framePoint ??
              frameCenter(entry.key),
          priority: entry.value,
          reason: answer.frameReasons[entry.key],
          tactics: answer.frameTactics[entry.key],
        ),
    ];
    final primary = candidates.where(
      (entry) => entry.priority == CastingPriority.high,
    );
    final first = primary.firstOrNull;
    final alternatives = candidates.where(
      (entry) =>
          entry.priority != CastingPriority.low && entry.point != first?.point,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final frame = constraints.biggest;
        Offset offset(FramePoint point) =>
            Offset(point.x * frame.width, point.y * frame.height);
        // Only a frame cell may describe cover beside the water. A projected
        // casting zone already identifies a specific place on the water.
        final water = frames.isEmpty || visibleWater.isEmpty
            ? null
            : (Path()..addPolygon(visibleWater.map(offset).toList(), true));
        Offset? place(FramePoint point, {Offset? avoid, bool exact = false}) {
          final preferred = offset(point);
          if (exact) {
            if ((water != null && !_onWater(water, preferred, frame: frame)) ||
                (avoid != null && (preferred - avoid).distance < 24)) {
              return null;
            }
            return preferred;
          }
          if (water == null) {
            return avoid == preferred ? null : preferred;
          }
          return _nearestWaterPoint(water, frame, preferred, avoid: avoid);
        }

        final recommended = first == null
            ? null
            : place(first.point, exact: first.tactics != null);
        final alternative =
            [
                  ...alternatives.where(
                    (entry) => entry.priority == CastingPriority.medium,
                  ),
                  ...alternatives.where(
                    (entry) => entry.priority == CastingPriority.high,
                  ),
                ]
                .map((entry) {
                  final point = place(
                    entry.point,
                    avoid: recommended,
                    exact: entry.tactics != null,
                  );
                  return point == null
                      ? null
                      : (
                          point: point,
                          reason: entry.reason,
                          tactics: entry.tactics,
                        );
                })
                .nonNulls
                .firstOrNull;
        return Stack(
          children: [
            if ((recommended != null && first?.reason != null) ||
                alternative?.reason != null)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surface
                        .withValues(alpha: .92),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 5,
                        children: [
                          const Icon(
                            Icons.circle,
                            size: 9,
                            color: AppPalette.success,
                          ),
                          Flexible(
                            child: Text(
                              l.fishingTapCastingPoint,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (recommended != null)
              _CastingMarker(
                key: const ValueKey('fishing-casting-recommended'),
                point: recommended,
                color: AppPalette.success,
                label: l.fishingCastingPriorityHigh,
                reason: first?.reason,
                tactics: first?.tactics,
              ),
            if (alternative != null)
              _CastingMarker(
                key: const ValueKey('fishing-casting-alternative'),
                point: alternative.point,
                color: AppPalette.warning,
                label: l.fishingCastingPriorityMedium,
                reason: alternative.reason,
                tactics: alternative.tactics,
              ),
          ],
        );
      },
    );
  }

  static bool _onWater(Path water, Offset point, {Size? frame}) {
    const inset = FishingPhotoAlignment.castingPointInset;
    final insetX = frame == null ? 12.0 : frame.width * inset;
    final insetY = frame == null ? 12.0 : frame.height * inset;
    return water.contains(point) &&
        water.contains(point.translate(-insetX, 0)) &&
        water.contains(point.translate(insetX, 0)) &&
        water.contains(point.translate(0, -insetY)) &&
        water.contains(point.translate(0, insetY));
  }

  static Offset? _nearestWaterPoint(
    Path water,
    Size frame,
    Offset preferred, {
    required Offset? avoid,
  }) {
    bool onWater(Offset point) =>
        (avoid == null || (point - avoid).distance >= 34) &&
        _onWater(water, point);

    if (onWater(preferred)) return preferred;
    final bounds = water.getBounds();
    // Search at most the diagonal of one reference cell from the AI target.
    var nearestDistance =
        (frame.width * frame.width + frame.height * frame.height) / 9;
    Offset? nearest;
    const divisions = 36;
    for (var column = 0; column < divisions; column++) {
      final x = bounds.left + bounds.width * (column + .5) / divisions;
      for (var row = 0; row < divisions; row++) {
        final point = Offset(
          x,
          bounds.top + bounds.height * (row + .5) / divisions,
        );
        final distance = (point - preferred).distanceSquared;
        if (distance < nearestDistance && onWater(point)) {
          nearestDistance = distance;
          nearest = point;
        }
      }
    }
    return nearest;
  }
}

class _CastingMarker extends StatelessWidget {
  const new({
    required this.point,
    required this.color,
    required this.label,
    required this.reason,
    required this.tactics,
    super.key,
  });

  final Offset point;
  final Color color;
  final String label;
  final String? reason;
  final CastingPointTactics? tactics;

  @override
  Widget build(BuildContext context) {
    final dot = SizedBox.square(
      dimension: 20,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: .25),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: AppPalette.white, width: 1.5),
            ),
          ),
        ),
      ),
    );
    final message = reason;
    final size = message == null ? 20.0 : 48.0;
    return Positioned(
      left: point.dx - size / 2,
      top: point.dy - size / 2,
      width: size,
      height: size,
      child: message == null
          ? Semantics(label: label, child: dot)
          : IconButton(
              icon: dot,
              tooltip: label,
              onPressed: () async {
                final access = ProviderScope.containerOf(
                  context,
                  listen: false,
                ).read(mediaOwnerContextProvider);
                await showDialog<void>(
                  context: context,
                  builder: (dialog) => Consumer(
                    builder: (_, ref, _) {
                      final current = ref.watch(mediaOwnerContextProvider);
                      if (current.ownerId != access.ownerId ||
                          current.sessionEpoch != access.sessionEpoch) {
                        return const SizedBox.shrink();
                      }
                      if (tactics case final pointTactics?) {
                        return FishingCastingTacticsDialog(
                          title: label,
                          tactics: pointTactics,
                        );
                      }
                      return AlertDialog(
                        title: Text(label),
                        content: SingleChildScrollView(child: Text(message)),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialog),
                            child: Text(
                              MaterialLocalizations.of(dialog).closeButtonLabel,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                );
              },
            ),
    );
  }
}
