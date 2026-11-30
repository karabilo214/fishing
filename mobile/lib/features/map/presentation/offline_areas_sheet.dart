import 'dart:async';

import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/domain/offline_area.dart';
import 'package:fishtactix/features/map/presentation/offline_areas_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Saved base map areas and saving the visible one (roadmap 2.4.2).
class OfflineAreasSheet extends ConsumerStatefulWidget {
  const new({
    required this.basemap,
    required this.visible,
    required this.zoom,
    super.key,
  });

  final Basemap basemap;

  /// The visible part of the map and its zoom when the sheet opened.
  final GeoBounds visible;
  final double zoom;

  @override
  ConsumerState<OfflineAreasSheet> createState() => _OfflineAreasSheetState();
}

class _OfflineAreasSheetState extends ConsumerState<OfflineAreasSheet> {
  OfflineAreasController get _controller =>
      ref.read(offlineAreasControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    unawaited(Future.microtask(() => _controller.load(widget.basemap)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final state = ref.watch(offlineAreasControllerProvider);
    final basemap = widget.basemap;
    final fits = OfflineAreasController.fits(
      basemap,
      widget.visible,
      widget.zoom,
    );
    final error = state.error ?? (fits ? null : OfflineAreaError.tooManyTiles);
    final progress = state.progress;

    String megabytes(int bytes) => l10n.offlineSizeMb(
      (NumberFormat.decimalPattern(
        locale,
      )..maximumFractionDigits = 1).format(bytes / (1024 * 1024)),
    );

    String percent(double value) =>
        NumberFormat.percentPattern(locale).format(value / 100);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.offlineMapsTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(l10n.offlineMapsBody, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
            if (progress != null) ...[
              LinearProgressIndicator(value: progress / 100),
              const SizedBox(height: 8),
              Text(
                '${l10n.offlineDownloading(percent(progress))}'
                ' · ${megabytes(state.downloadedBytes)}',
              ),
            ] else
              FilledButton.icon(
                icon: const Icon(Icons.download_for_offline_outlined),
                label: Text(l10n.offlineSaveArea),
                onPressed: fits
                    ? () => unawaited(
                        _controller.save(basemap, widget.visible, widget.zoom),
                      )
                    : null,
              ),
            if (error != null && progress == null) ...[
              const SizedBox(height: 8),
              Text(
                switch (error) {
                  OfflineAreaError.tooManyTiles => l10n.offlineTooManyTiles,
                  OfflineAreaError.tooManyBytes => l10n.offlineTooManyBytes,
                  OfflineAreaError.failed => l10n.offlineFailed,
                },
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (state.areas.isEmpty)
              Text(l10n.offlineNoAreas, style: theme.textTheme.bodyMedium)
            else
              for (final area in state.areas)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.map_outlined),
                  title: Text(
                    l10n.offlineAreaTitle(
                      DateFormat.yMMMd(locale).format(area.createdAt.toLocal()),
                    ),
                  ),
                  subtitle: Text(
                    area.complete
                        ? megabytes(area.bytes)
                        : l10n.offlineAreaIncomplete,
                  ),
                  trailing: IconButton(
                    tooltip: l10n.offlineDelete,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: state.downloading
                        ? null
                        : () => unawaited(_controller.delete(basemap, area.id)),
                  ),
                ),
            if ((basemap.offlineMaxTiles, basemap.offlineMaxBytes) case (
              final int tiles,
              final int bytes,
            )) ...[
              const SizedBox(height: 8),
              Text(
                l10n.offlineLimits(
                  NumberFormat.decimalPattern(locale).format(tiles),
                  megabytes(bytes),
                ),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
