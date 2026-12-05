import 'dart:io';

import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_camera_capture.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_casting_photo_input.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_place_photo_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_casting_overlay.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_events_panel.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_stage.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_screen.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_sync_conflicts.dart';
import 'package:fishtactix/features/map/data/map_facts_providers.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/no_bite/presentation/no_bite_panel.dart';
import 'package:fishtactix/features/photo_analysis/data/photo_analysis_repository.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/photo_analysis/presentation/photo_analysis_panel.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The short on-water flow. The detailed session editor remains on More.
class FishingPhotoScreen extends ConsumerStatefulWidget {
  const new({this.initialInput, super.key});
  final FishingStartInput? initialInput;

  @override
  ConsumerState<FishingPhotoScreen> createState() => _FishingPhotoScreenState();
}

class _FishingPhotoScreenState extends ConsumerState<FishingPhotoScreen> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  bool busy = false;
  bool grid = true;
  String? _autoNoticeSessionId;
  String? _selectionSession;
  FishingStartInput? _selectionApplied;

  bool get current =>
      mounted &&
      access.ownerId != null &&
      ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;

  void clearNotice() {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..removeCurrentSnackBar();
  }

  Future<void> capture() async {
    if (!current || busy) return;
    clearNotice();
    setState(() => busy = true);
    final l = AppLocalizations.of(context);
    try {
      final result = await ref
          .read(fishingPlacePhotoRepositoryProvider)
          .captureAndStart(
            access.ownerId!,
            input: widget.initialInput,
            nativeCapture: Platform.isAndroid
                ? () {
                    final number = NumberFormat('0.#', l.localeName);
                    return FishingCameraCapture.take(
                      captureLabel: l.fishingPlaceCapture,
                      heightLabel: l.fishingCameraHeight,
                      heightValues: [
                        for (var step = 1; step <= 10; step++)
                          '${number.format(step / 2)} ${l.unitM}',
                      ],
                    );
                  }
                : null,
          );
      if (!current || result.status == FishingPlacePhotoStatus.cancelled) {
        return;
      }
      if (result.status != FishingPlacePhotoStatus.captured) {
        failed();
      }
    } on Object {
      if (current) failed();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void failed() {
    if (!current) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).fishingSaveFailed)),
    );
  }

  Future<void> more({String? completedSessionId}) async {
    if (!current || busy) return;
    clearNotice();
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => FishingScreen(
          initialInput: widget.initialInput,
          initialSessionId: completedSessionId,
          detailsMode: true,
        ),
      ),
    );
  }

  void depths(GridPoint? point) {
    if (!current || busy) return;
    clearNotice();
    if (point != null) {
      ref.read(mapFocusProvider.notifier).request = MapFocus(
        point.latitude,
        point.longitude,
      );
    }
    context.go(AppRoutes.map);
  }

  Future<CastingPhotoInput?> _castingInput(CastingPhotoKey key) async {
    final provider = fishingCastingPhotoInputProvider(key);
    final subscription = ref.listenManual(provider, (_, _) {});
    try {
      return await ref.read(provider.future);
    } finally {
      subscription.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.watch(mediaOwnerContextProvider);
    if (!current) {
      return Scaffold(
        appBar: AppBar(title: Text(l.navFishing)),
        body: Center(child: AvailableText(l.noData)),
      );
    }
    final owner = access.ownerId!;
    ref.listen(fishingAutoUiProvider, (_, next) {
      final state = next.value;
      final id = state?.sessionId;
      if (!current ||
          state?.owner != owner ||
          state?.phase != 'completed' ||
          id == null ||
          id == _autoNoticeSessionId) {
        return;
      }
      _autoNoticeSessionId = id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!current) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l.fishingAutoCompleted),
            action: SnackBarAction(
              label: l.fishingSummaryTitle,
              onPressed: () => more(completedSessionId: id),
            ),
          ),
        );
      });
    });
    final active = ref.watch(activeFishingSessionProvider(owner));
    final session = active.value;
    final selection = widget.initialInput;
    if (session != null &&
        selection?.waterbodyId != null &&
        (_selectionSession != session.id ||
            !identical(_selectionApplied, selection))) {
      _selectionSession = session.id;
      _selectionApplied = selection;
      final route = ModalRoute.of(context);
      bool selectionCurrent() =>
          current &&
          identical(widget.initialInput, selection) &&
          _selectionSession == session.id &&
          ref.read(activeFishingSessionProvider(owner)).value?.id ==
              session.id &&
          (route?.isCurrent ?? true) &&
          TickerMode.valuesOf(context).enabled;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!selectionCurrent()) return;
        await ref
            .read(fishingSpeciesSuggestionsRepositoryProvider)
            .selectForecastContext(
              owner,
              session.id,
              selection!,
              selectionIsCurrent: selectionCurrent,
            );
      });
    }
    final forecast = session == null
        ? null
        : ref
              .watch(
                fishingForecastContextProvider((owner: owner, id: session.id)),
              )
              .asData
              ?.value;
    final photos = session == null
        ? const <FishingPlacePhoto>[]
        : ref
                  .watch(
                    fishingPlacePhotosProvider((owner: owner, id: session.id)),
                  )
                  .value ??
              const <FishingPlacePhoto>[];
    final photo = photos.firstOrNull;
    final verifiedBytes = photo == null
        ? null
        : ref
              .watch(
                fishingPlaceImageProvider((
                  owner: owner,
                  photoId: photo.id,
                  thumbnail: false,
                )),
              )
              .asData
              ?.value;
    final assets = photo == null
        ? null
        : ref.watch(mediaAssetsProvider(owner)).asData?.value;
    final variant = assets
        ?.where((value) => value.id == photo?.mediaId && value.ownerId == owner)
        .firstOrNull
        ?.processed;
    // The image and frame grid share the persisted dimensions. Do not draw
    // a guessed square while the independently watched manifest is loading.
    final bytes = variant == null ? null : verifiedBytes;
    final aspect = variant == null ? 1.0 : variant.width / variant.height;
    final waterbodyId = forecast == null
        ? session?.input.waterbodyId ?? widget.initialInput?.waterbodyId
        : forecast.waterbodyId;
    final language = l.localeName.split('_').first;
    final zone = bytes == null || photo == null || !access.cloudAllowed
        ? null
        : ref
              .watch(photoAnalysesProvider(owner))
              .asData
              ?.value
              .where(
                (analysis) =>
                    analysis.photoLinkId == photo.id &&
                    analysis.photoLinkVersion == photo.version &&
                    analysis.sessionId == photo.sessionId &&
                    analysis.localSha256 == photo.localProcessedSha256 &&
                    analysis.mediaId == photo.mediaId &&
                    analysis.waterbodyId == waterbodyId &&
                    analysis.language == language,
              )
              .firstOrNull
              ?.answer
              ?.selectedZone;
    final details = waterbodyId == null
        ? null
        : ref
              .watch(waterbodyFactsProvider((id: waterbodyId, section: null)))
              .asData
              ?.value
              ?.details;
    // The catalogue point centres the map only; it never becomes a fishing
    // location or a location event.
    final cataloguePoint = details == null
        ? null
        : GridPoint(details.centroidLatitude, details.centroidLongitude);
    final point = forecast != null
        ? forecast.point ?? cataloguePoint
        : session?.input.section ??
              session?.input.point ??
              widget.initialInput?.section ??
              widget.initialInput?.point ??
              cataloguePoint;

    return Theme(
      data: _fishingPhotoTheme(Theme.of(context)),
      child: Scaffold(
        appBar: AppBar(title: Text(l.navFishing)),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            const FishingSyncConflictNotice(),
            FishingPhotoStage(
              photo: bytes == null
                  ? null
                  : Image.memory(
                      bytes,
                      key: ValueKey('${access.sessionEpoch}:${photo!.id}'),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          Center(child: Text(l.fishingPlacePhotoUnavailable)),
                    ),
              hasPhoto: bytes != null,
              photoAspectRatio: aspect,
              castingOverlay: zone == null
                  ? null
                  : FishingCastingOverlay(zone: zone),
              showGrid: grid,
              title: photo == null
                  ? l.fishingPlaceTitle
                  : l.fishingPlacePhotoUnavailable,
              captureLabel: l.fishingPlaceCapture,
              gridLabel: l.fishingStageGrid,
              depthLabel: l.fishingDepths,
              moreLabel: l.navMore,
              onCapture: busy || active.isLoading ? null : capture,
              onGrid: busy ? null : () => setState(() => grid = !grid),
              onDepth: busy ? null : () => depths(point),
              onMore: busy ? null : more,
            ),
            if (busy) const LinearProgressIndicator(),
            const SizedBox(height: 16),
            if (bytes != null) ...[
              PhotoAnalysisPanel(
                key: ValueKey(
                  'photo-analysis-${access.sessionEpoch}:'
                  '${photo!.id}:${photo.version}',
                ),
                photo: photo,
                waterbodyId: waterbodyId,
                casting: () => _castingInput((
                  owner: owner,
                  photoId: photo.id,
                  photoSha256: photo.localProcessedSha256,
                  waterbodyId: waterbodyId,
                  method: session?.input.method,
                  targetSpecies: session?.input.targetSpecies?.scientificName,
                )),
              ),
              const SizedBox(height: 16),
            ],
            if (session != null) ...[
              FishingEventsPanel(
                key: ValueKey(session.id),
                session: session,
                compact: true,
              ),
              const SizedBox(height: 16),
              NoBitePanel(
                key: ValueKey('no-bite-${access.sessionEpoch}:${session.id}'),
                session: session,
              ),
              FishingSpeciesSuggestionsPanel(
                key: ValueKey('fishing-suggestions-${session.id}'),
                owner: owner,
                sessionId: session.id,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

ThemeData _fishingPhotoTheme(ThemeData base) {
  final colors = base.colorScheme;
  final foreground = WidgetStateProperty.resolveWith<Color?>(
    (states) => colors.onSurface.withValues(
      alpha: states.contains(WidgetState.disabled) ? .38 : 1,
    ),
  );
  ButtonStyle labels(ButtonStyle? style) => (style ?? const ButtonStyle())
      .copyWith(foregroundColor: foreground, iconColor: foreground);
  final fill = colors.brightness == Brightness.dark
      ? Color.alphaBlend(colors.primary.withValues(alpha: .18), colors.surface)
      : colors.primary;
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: colors.onSurface,
      displayColor: colors.onSurface,
    ),
    iconTheme: base.iconTheme.copyWith(color: colors.onSurface),
    filledButtonTheme: FilledButtonThemeData(
      style: labels(base.filledButtonTheme.style).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith<Color?>(
          (states) => states.contains(WidgetState.disabled)
              ? colors.onSurface.withValues(alpha: .12)
              : fill,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: labels(base.outlinedButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(
      style: labels(base.textButtonTheme.style),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: labels(base.iconButtonTheme.style),
    ),
  );
}
