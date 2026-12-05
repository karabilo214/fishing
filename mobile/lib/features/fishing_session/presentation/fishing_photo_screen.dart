import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_camera_capture.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_casting_photo_input.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_location_context.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_place_photo_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_projected_depths.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_casting_candidates.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_projected_depth.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_casting_overlay.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_events_panel.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_alignment_dialog.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_depth_overlay.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_stage.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_water_editor.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_screen.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_sync_conflicts.dart';
import 'package:fishtactix/features/map/data/map_facts_providers.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/no_bite/presentation/no_bite_panel.dart';
import 'package:fishtactix/features/photo_analysis/data/photo_analysis_repository.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:fishtactix/features/photo_analysis/presentation/photo_analysis_panel.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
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
  bool showDepths = true;
  String? _selectedPhotoId;
  String? _autoNoticeSessionId;
  String? _selectionSession;
  FishingStartInput? _selectionApplied;
  (String, String)? _automaticSelection;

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
      } else {
        setState(() => _selectedPhotoId = result.photo?.id);
      }
    } on Object {
      if (current) failed();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> attachPhoto(FishingSession session) async {
    if (!current || busy) return;
    clearNotice();
    setState(() => busy = true);
    try {
      final owner = access.ownerId!;
      final media = await ref
          .read(mediaRepositoryProvider)
          .pickForAttachment(MediaPurpose.waterbody, ImageSource.gallery);
      if (media == null ||
          !current ||
          ref.read(activeFishingSessionProvider(owner)).value?.id !=
              session.id) {
        return;
      }
      final result = await ref
          .read(fishingPlacePhotoRepositoryProvider)
          .attachExisting(owner, session.id, mediaId: media);
      if (current) {
        if (result.status == FishingPlacePhotoStatus.captured) {
          setState(() => _selectedPhotoId = result.photo?.id);
        } else {
          failed();
        }
      }
    } on Object {
      failed();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> alignPhoto(
    FishingPlacePhoto photo,
    GridPoint? point,
    FishingPhotoAlignment? previous,
  ) async {
    if (!current || busy) return;
    final maps = ref.read(mapRepositoryProvider);
    final alignment = await showDialog<FishingPhotoAlignment>(
      context: context,
      builder: (_) => FishingPhotoAlignmentDialog(
        point: point,
        previous: previous,
        suggestHeading: (point) async {
          final cached = await maps.savedAt(point.latitude, point.longitude);
          final facts =
              cached ??
              await maps.discoverAt(
                point,
                GridPoint.rounded(point.latitude, point.longitude),
              );
          return FishingPhotoAlignment.suggestedHeading(point, facts?.outline);
        },
      ),
    );
    await savePhotoAlignment(photo, alignment);
  }

  Future<void> editPhotoWater({
    required FishingPlacePhoto photo,
    required Uint8List bytes,
    required double aspect,
    required FishingPhotoAlignment alignment,
    required FishingPhotoDepthView? depths,
    required double? maxDistanceM,
  }) async {
    if (!current || busy) return;
    final updated = await Navigator.of(context, rootNavigator: true)
        .push<FishingPhotoAlignment>(
          MaterialPageRoute(
            builder: (_) => FishingPhotoWaterEditor(
              photo: bytes,
              aspect: aspect,
              alignment: alignment,
              depths: depths?.grid,
              maxDistanceM: maxDistanceM,
            ),
          ),
        );
    await savePhotoAlignment(photo, updated);
  }

  Future<void> savePhotoAlignment(
    FishingPlacePhoto photo,
    FishingPhotoAlignment? alignment,
  ) async {
    if (alignment == null || !current) return;
    try {
      final repo = ref.read(fishingPlacePhotoRepositoryProvider);
      if (await repo.saveAlignment(photo, alignment)) {
        if (current) setState(() => showDepths = true);
      } else {
        failed();
      }
    } on Exception {
      failed();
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
    final selectedTarget = ref
        .watch(fishingTargetProvider(owner))
        .asData
        ?.value;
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
    final photo =
        photos.where((item) => item.id == _selectedPhotoId).firstOrNull ??
        (photos.isEmpty
            ? null
            : photos.reduce(
                (latest, next) =>
                    next.linkedAt.isAfter(latest.linkedAt) ? next : latest,
              ));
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
    final imageAspect = photo == null
        ? null
        : ref.watch(
            mediaAssetsProvider(owner).select((state) {
              final variant = state.asData?.value
                  .where(
                    (asset) =>
                        asset.id == photo.mediaId && asset.ownerId == owner,
                  )
                  .firstOrNull
                  ?.processed;
              return variant == null ? null : variant.width / variant.height;
            }),
          );
    // The image and frame grid share the persisted dimensions. Do not draw
    // a guessed square while the independently watched manifest is loading.
    final bytes = imageAspect == null ? null : verifiedBytes;
    final aspect = imageAspect ?? 1.0;
    final recordedPoint =
        forecast?.point ??
        session?.input.section ??
        session?.input.point ??
        widget.initialInput?.section ??
        widget.initialInput?.point;
    final livePoint = session == null
        ? null
        : ref.watch(fishingLivePointProvider).asData?.value;
    final areaPoint = livePoint ?? recordedPoint;
    final knownId =
        forecast?.waterbodyId ??
        (forecast == null ? session?.input.waterbodyId : null) ??
        widget.initialInput?.waterbodyId;
    final located = session == null || areaPoint == null || knownId != null
        ? null
        : ref.watch(fishingLocatedWaterbodyProvider(areaPoint)).asData?.value;
    final waterbodyId = knownId ?? located?.summary.id;
    if (session != null && located != null && areaPoint != null) {
      final resolution = (session.id, located.summary.id);
      if (_automaticSelection != resolution) {
        _automaticSelection = resolution;
        bool selectionCurrent() =>
            current &&
            _automaticSelection == resolution &&
            (ModalRoute.of(context)?.isCurrent ?? true) &&
            widget.initialInput?.waterbodyId == null &&
            ref
                    .read(
                      fishingForecastContextProvider((
                        owner: owner,
                        id: session.id,
                      )),
                    )
                    .asData
                    ?.value
                    ?.waterbodyId ==
                null;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!selectionCurrent()) return;
          await ref
              .read(fishingSpeciesSuggestionsRepositoryProvider)
              .selectForecastContext(
                owner,
                session.id,
                FishingStartInput(
                  waterbodyId: located.summary.id,
                  placeName: located.summary.localizedName(l.localeName),
                  point: GridPoint.rounded(
                    areaPoint.latitude,
                    areaPoint.longitude,
                  ),
                ),
                selectionIsCurrent: selectionCurrent,
              );
        });
      }
    }
    final depthBands =
        session == null || areaPoint == null || waterbodyId == null
        ? const <PhotoDepthBand>[]
        : ref
                  .watch(
                    fishingDepthBandsProvider((
                      waterbodyId: waterbodyId,
                      point: areaPoint,
                    )),
                  )
                  .value ??
              const <PhotoDepthBand>[];
    final suggestions = session == null || waterbodyId == null
        ? null
        : ref
              .watch(
                fishingSpeciesSuggestionsProvider((
                  owner: owner,
                  id: session.id,
                )),
              )
              .asData
              ?.value;
    final activity =
        suggestions?.waterbodyId == waterbodyId && suggestions != null
        ? [
            for (final fish in suggestions.items)
              if (CastingPhotoInput.validTarget(fish.scientificName) != null &&
                  fish.index.isFinite &&
                  fish.index >= 0 &&
                  fish.index <= 100)
                PhotoActivityIndex(
                  fish.scientificName,
                  fish.index,
                  regional: suggestions.regional,
                  physiology: {
                    for (final component in fish.assessment.biology.entries)
                      if (component.value.value case final value?
                          when value.isFinite && value >= 0 && value <= 1)
                        component.key: value,
                  },
                ),
          ]
        : const <PhotoActivityIndex>[];
    final language = l.localeName.split('_').first;
    final analysis = bytes == null || photo == null || !access.cloudAllowed
        ? null
        : ref
              .watch(photoAnalysesProvider(owner))
              .asData
              ?.value
              .where(
                (analysis) =>
                    analysis.result != null &&
                    analysis.photoLinkId == photo.id &&
                    analysis.photoLinkVersion == photo.version &&
                    analysis.sessionId == photo.sessionId &&
                    analysis.localSha256 == photo.localProcessedSha256 &&
                    analysis.mediaId == photo.mediaId &&
                    analysis.waterbodyId == waterbodyId &&
                    analysis.targetSpecies == selectedTarget &&
                    analysis.language == language,
              )
              .firstOrNull
              ?.answer;
    final photoKey = photo == null || bytes == null
        ? null
        : (
            owner: owner,
            photoId: photo.id,
            photoSha256: photo.localProcessedSha256,
          );
    final calibration = photoKey == null
        ? null
        : ref.watch(fishingPhotoCalibrationProvider(photoKey)).asData?.value;
    final alignment = calibration?.alignment;
    final camera = calibration?.camera;
    final photoPoint =
        alignment?.point ??
        (camera == null ? null : GridPoint(camera.latitude, camera.longitude));
    final photoLocation = photoPoint == null
        ? null
        : ref.watch(fishingLocatedWaterbodyProvider(photoPoint));
    final depthBody =
        photoLocation?.asData?.value?.summary.id ??
        (alignment == null ? waterbodyId : null);
    final photoDepths = photoKey == null || depthBody == null
        ? null
        : ref.watch(
            fishingProjectedDepthsProvider((
              photo: photoKey,
              waterbodyId: depthBody,
              aspectRatio: aspect,
            )),
          );
    final availableDepths =
        photoDepths?.asData?.value.cells ?? const <ProjectedFishingDepth>[];
    final castingRange = fishingCastingRange(
      session?.input.method ?? 'spinning',
    );
    final projectedDepths = castingRange == null
        ? availableDepths
        : availableDepths
              .where((cell) => cell.distanceM <= castingRange.maxM)
              .toList();
    final String? coverageNotice;
    if (showDepths &&
        projectedDepths.isEmpty &&
        availableDepths.isNotEmpty &&
        castingRange != null) {
      final format = MeasurementFormatter(
        units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
        l10n: l,
      );
      coverageNotice = l.fishingDepthOutsideCastingRange(
        format.length(castingRange.maxM),
      );
    } else {
      coverageNotice = null;
    }
    final canAlignPhoto = photoKey != null && camera == null;
    final facts = waterbodyId == null
        ? null
        : ref
                  .watch(
                    waterbodyFactsProvider((id: waterbodyId, section: null)),
                  )
                  .asData
                  ?.value ??
              located;
    final details = facts?.details;
    final namedWaterbody = facts?.summary.localizedName(l.localeName);
    final point =
        areaPoint ??
        (details == null
            ? null
            : GridPoint(details.centroidLatitude, details.centroidLongitude));

    return Theme(
      data: _fishingPhotoTheme(Theme.of(context)),
      child: Scaffold(
        appBar: AppBar(title: Text(l.navFishing)),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            const FishingSyncConflictNotice(),
            if (namedWaterbody case final name?)
              Text(name, style: Theme.of(context).textTheme.titleMedium),
            if (coverageNotice != null) Text(coverageNotice),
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
              photoSettings: session == null
                  ? null
                  : PopupMenuButton<VoidCallback>(
                      key: const ValueKey('fishing-photo-settings'),
                      tooltip: l.fishingPhotoSettings,
                      enabled: !busy,
                      position: PopupMenuPosition.under,
                      style: IconButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.surface,
                        foregroundColor: Theme.of(context)
                            .colorScheme
                            .onSurface,
                      ),
                      icon: const Icon(Icons.settings_outlined),
                      onSelected: (action) => action(),
                      itemBuilder: (_) => [
                        if (canAlignPhoto && photo != null)
                          PopupMenuItem(
                            value: () =>
                                alignPhoto(photo, areaPoint, alignment),
                            child: Text(
                              alignment == null
                                  ? l.fishingAlignmentTitle
                                  : l.fishingAlignmentApproximate,
                            ),
                          ),
                        if (alignment != null && bytes != null && photo != null)
                          PopupMenuItem(
                            value: () => editPhotoWater(
                              photo: photo,
                              bytes: bytes,
                              aspect: aspect,
                              alignment: alignment,
                              depths: photoDepths?.asData?.value,
                              maxDistanceM: castingRange?.maxM,
                            ),
                            child: Text(l.fishingWaterBoundary),
                          ),
                        PopupMenuItem(
                          value: () => attachPhoto(session),
                          child: Text(l.mediaGallery),
                        ),
                      ],
                    ),
              hasPhoto: bytes != null,
              photoAspectRatio: aspect,
              castingOverlay: analysis == null
                  ? null
                  : FishingCastingOverlay(
                      answer: analysis,
                      visibleWater: alignment?.visibleWater ?? const [],
                    ),
              depthOverlay: showDepths && projectedDepths.isNotEmpty
                  ? FishingPhotoDepthOverlay(
                      cells: projectedDepths,
                      visibleWater: alignment?.visibleWater ?? const [],
                    )
                  : null,
              showGrid: grid && analysis == null,
              title: photo == null
                  ? l.fishingPlaceTitle
                  : l.fishingPlacePhotoUnavailable,
              captureLabel: l.fishingPlaceCapture,
              gridLabel: l.fishingStageGrid,
              depthLabel: l.fishingDepths,
              moreLabel: l.navMore,
              onCapture: busy || active.isLoading ? null : capture,
              onGrid: busy || analysis != null
                  ? null
                  : () => setState(() => grid = !grid),
              onDepth: busy
                  ? null
                  : () {
                      if (canAlignPhoto && alignment == null && photo != null) {
                        unawaited(alignPhoto(photo, areaPoint, null));
                      } else if (projectedDepths.isEmpty) {
                        depths(photoPoint ?? point);
                      } else {
                        setState(() => showDepths = !showDepths);
                      }
                    },
              onMore: busy ? null : more,
            ),
            if (alignment != null &&
                showDepths &&
                projectedDepths.isEmpty &&
                coverageNotice == null)
              Text(
                photoLocation?.isLoading == true ||
                        photoDepths?.isLoading == true ||
                        photoDepths?.asData?.value.pending == true
                    ? l.depthGridPreparing
                    : l.fishingAlignmentEmpty,
              ),
            if (!access.cloudAllowed && bytes != null && photo != null)
              PhotoAnalysisPanel(photo: photo, waterbodyId: waterbodyId),
            if (busy) const LinearProgressIndicator(),
            const SizedBox(height: 16),
            if (session != null) ...[
              FishingEventsPanel(
                key: ValueKey(session.id),
                session: session,
                compact: true,
              ),
              const SizedBox(height: 16),
              if (access.cloudAllowed) ...[
                PhotoAnalysisPanel(
                  key: ValueKey(
                    'fishing-advice-${access.sessionEpoch}:${session.id}',
                  ),
                  activeSessionId: session.id,
                  photo: photo,
                  waterbodyId: waterbodyId,
                  activity: activity,
                  depthBands: depthBands,
                  forecastPoint: waterbodyId == null ? null : areaPoint,
                  targetSpecies: selectedTarget,
                  frameWaterPoints: alignment?.castingPoints ?? const [],
                  casting: photo == null
                      ? null
                      : () => _castingInput((
                          owner: owner,
                          photoId: photo.id,
                          photoSha256: photo.localProcessedSha256,
                          waterbodyId: waterbodyId,
                          method: session.input.method,
                          targetSpecies:
                              selectedTarget ??
                              session.input.targetSpecies?.scientificName,
                        )),
                ),
                const SizedBox(height: 8),
              ],
              NoBitePanel(
                key: ValueKey('no-bite-${access.sessionEpoch}:${session.id}'),
                session: session,
              ),
              const SizedBox(height: 20),
              FishingSpeciesSuggestionsPanel(
                key: ValueKey('fishing-suggestions-${session.id}'),
                owner: owner,
                sessionId: session.id,
                waterbodyId: waterbodyId,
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
