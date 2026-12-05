import 'dart:async';

import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/photo_analysis/data/photo_analysis_repository.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_feedback_control.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Results are read from SQLite. Paid requests require explicit consent.
class PhotoAnalysisPanel extends ConsumerStatefulWidget {
  const new({
    this.photo,
    this.activeSessionId,
    this.waterbodyId,
    this.casting,
    this.frameWaterPoints,
    this.activity = const [],
    this.depthBands = const [],
    this.forecastPoint,
    this.targetSpecies,
    super.key,
  });
  final FishingPlacePhoto? photo;
  final String? activeSessionId;
  final String? waterbodyId;
  final Future<CastingPhotoInput?> Function()? casting;
  final List<FramePoint>? frameWaterPoints;
  final List<PhotoActivityIndex> activity;
  final List<PhotoDepthBand> depthBands;
  final GridPoint? forecastPoint;
  final String? targetSpecies;
  @override
  ConsumerState<PhotoAnalysisPanel> createState() => _PhotoAnalysisPanelState();
}

class _PhotoAnalysisPanelState extends ConsumerState<PhotoAnalysisPanel> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  Timer? timer;
  bool busy = false;
  bool get current =>
      mounted &&
      (widget.photo == null || widget.photo?.ownerId == access.ownerId) &&
      ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch &&
      ref.read(mediaOwnerContextProvider).cloudAllowed;
  @override
  void initState() {
    super.initState();
    if (access.ownerId == null || access.ownerId == 'guest') return;
    timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!current || busy) return;
      final records =
          ref.read(photoAnalysesProvider(access.ownerId!)).asData?.value ?? [];
      for (final saved in records) {
        if (matches(saved) &&
            saved.language ==
                AppLocalizations.of(context).localeName.split('_').first &&
            saved.pending &&
            saved.operationId != null) {
          unawaited(
            ref
                .read(photoAnalysisRepositoryProvider)
                .poll(saved.owner, saved.id),
          );
          break;
        }
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  bool matches(SavedPlacePhotoAnalysis saved) {
    final photo = widget.photo;
    final session = widget.activeSessionId ?? photo?.sessionId;
    return saved.liveSession == (widget.activeSessionId != null) &&
        saved.sessionId == session &&
        saved.waterbodyId == widget.waterbodyId &&
        saved.targetSpecies == widget.targetSpecies &&
        (saved.mediaId == null ||
            (saved.photoLinkId == photo?.id &&
                saved.photoLinkVersion == photo?.version &&
                saved.localSha256 == photo?.localProcessedSha256 &&
                saved.mediaId == photo?.mediaId));
  }

  Future<void> action(Future<void> Function() work) async {
    if (busy || !current) return;
    setState(() => busy = true);
    try {
      await work();
    } on Object {
      if (mounted && current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).recServiceUnavailable),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> consent({bool recover = false, bool withPhoto = false}) async {
    final l = AppLocalizations.of(context);
    final disclosure = widget.activeSessionId == null
        ? l.photoAnalysisDisclosure
        : withPhoto
        ? '${l.fishingAdviceDisclosure}\n\n${l.photoAnalysisDisclosure}'
        : l.fishingAdviceDisclosure;
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(recover ? l.recognitionRecover : l.fishingAdviceTitle),
            content: SingleChildScrollView(
              child: Text(
                recover
                    ? '${l.recognitionRecoverConsent}\n\n$disclosure'
                    : disclosure,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: Text(l.tackleCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(l.confirmButton),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final accessNow = ref.watch(mediaOwnerContextProvider);
    Widget gate() => ActionWithExplanation(
      label: l.recognitionSignIn,
      message: l.photoAnalysisGate,
      infoKey: const ValueKey('photo-analysis-sign-in-info'),
      onPressed: () => context.push<void>('/login'),
    );
    if (!current || !accessNow.cloudAllowed) return gate();
    final verified = ref.watch(photoAnalysisAllowedProvider(access.ownerId!));
    if (verified.asData?.value != true) return gate();
    final owner = access.ownerId!;
    final photo = widget.photo;
    final records = ref.watch(photoAnalysesProvider(owner)).asData?.value ?? [];
    final assets = ref.watch(mediaAssetsProvider(owner)).asData?.value ?? [];
    final asset = assets
        .where((a) => a.ownerId == owner && a.id == photo?.mediaId)
        .firstOrNull;
    String? source;
    final variants = asset?.remote?['variants'];
    if (variants is List<Object?>) {
      for (final v in variants) {
        if (v is Map<String, Object?> &&
            v['variant'] == 'processed' &&
            v['sha256'] is String) {
          source = v['sha256']! as String;
        }
      }
    }
    final ready =
        asset != null &&
        !asset.remoteDeleted &&
        asset.processed?.sha256 == photo?.localProcessedSha256 &&
        source != null;
    final sourceUnavailable =
        asset == null ||
        asset.remoteDeleted ||
        asset.processed?.sha256 != photo?.localProcessedSha256;
    final saved = records
        .where(
          (s) =>
              matches(s) &&
              s.language == l.localeName.split('_').first &&
              (s.mediaId == null || s.sourceSha256 == source),
        )
        .firstOrNull;
    final answer = saved?.mediaId == null || ready ? saved?.answer : null;
    final repo = ref.read(photoAnalysisRepositoryProvider);
    final tackle =
        answer?.advice.any((item) => item.tackleIds.isNotEmpty) == true
        ? ref.watch(tackleItemsProvider(owner)).asData?.value ??
              const <TackleItem>[]
        : const <TackleItem>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (photo != null && !ready) ...[
          InformationNotice(
            text: sourceUnavailable
                ? l.recognitionSourceUnavailable
                : l.recognitionUploadFirst,
          ),
          if (!sourceUnavailable)
            OutlinedButton(
              key: const ValueKey('photo-analysis-upload'),
              onPressed: busy
                  ? null
                  : () => action(
                      () => ref
                          .read(mediaRepositoryProvider)
                          .enqueueUpload(owner, photo.mediaId),
                    ),
              child: Text(l.mediaUpload),
            ),
        ],
        OutlinedButton.icon(
          key: const ValueKey('fishing-place-analyze'),
          onPressed:
              busy ||
                  (!ready && widget.activeSessionId == null) ||
                  saved?.pending == true
              ? null
              : () async {
                  if (await consent(withPhoto: ready) && current) {
                    await action(() async {
                      final photo = ready ? widget.photo : null;
                      final session = widget.activeSessionId;
                      final waterbody = widget.waterbodyId;
                      final target = widget.targetSpecies;
                      final casting = photo == null
                          ? null
                          : await widget.casting?.call();
                      if (!current ||
                          (photo != null &&
                              (widget.photo?.id != photo.id ||
                                  widget.photo?.version != photo.version)) ||
                          widget.activeSessionId != session ||
                          widget.waterbodyId != waterbody ||
                          widget.targetSpecies != target) {
                        return;
                      }
                      await repo.start(
                        photo,
                        l.localeName.split('_').first,
                        waterbodyId: waterbody,
                        casting: casting,
                        frameWaterPoints: widget.frameWaterPoints,
                        activity: widget.activity,
                        activeSessionId: session,
                        depthBands: widget.depthBands,
                        forecastPoint: widget.forecastPoint,
                        targetSpecies: target,
                      );
                    });
                  }
                },
          icon: const Icon(Icons.auto_awesome_outlined),
          label: Text(
            widget.activeSessionId == null
                ? l.fishingPlaceAnalyze
                : l.fishingAdviceTitle,
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        if (saved != null) ...[
          if (saved.phase == 'uncertain')
            InformationNotice(text: l.recognitionUncertain),
          if (saved.errorCode == 'recognition_source_unavailable')
            InformationNotice(text: l.recognitionSourceUnavailable),
          if (saved.errorCode == 'quota_exhausted')
            InformationNotice(text: l.recQuotaExhausted),
          if (saved.phase == 'failed')
            InformationNotice(text: l.recServiceUnavailable),
          if (saved.pending && saved.phase != 'uncertain')
            InformationNotice(text: l.recognitionPending),
          if (saved.phase == 'uncertain')
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (await consent(
                            recover: true,
                            withPhoto: saved.mediaId != null,
                          ) &&
                          current) {
                        await action(() => repo.submit(owner, saved.id));
                      }
                    },
              child: Text(l.recognitionRecover),
            ),
          if (saved.operationId != null && saved.pending)
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => action(() => repo.poll(owner, saved.id)),
              child: Text(l.recognitionCheck),
            ),
        ],
        if (answer != null) ...[
          if (widget.activeSessionId == null) Text(l.recognitionSaved),
          Text(
            DateFormat.yMd(l.localeName)
                .add_jm()
                .format(answer.checkedAt.toLocal()),
          ),
          if (answer.status == 'unavailable')
            InformationNotice(text: l.recServiceUnavailable),
          if (widget.activeSessionId == null && answer.findings.isNotEmpty) ...[
            Text(l.photoAnalysisFrameNotice),
            for (final kind in ['observation', 'assumption'])
              if (answer.findings.any((finding) => finding.kind == kind)) ...[
                Text(
                  kind == 'observation'
                      ? l.photoAnalysisObservations
                      : l.photoAnalysisAssumptions,
                ),
                for (final finding in answer.findings.where(
                  (f) => f.kind == kind,
                ))
                  ListTile(
                    title: Text(finding.cells.join(', ')),
                    subtitle: Text(finding.text),
                  ),
              ],
          ],
          for (var i = 0; i < answer.advice.length; i++) ...[
            InformationNotice(
              text: [
                answer.advice[i].title,
                answer.advice[i].reason,
                for (final item in tackle)
                  if (answer.advice[i].tackleIds.contains(item.id)) item.name,
                ...answer.advice[i].warnings,
              ].join('\n'),
            ),
            if (i < answer.feedbackTargets.length &&
                answer.feedbackTargets[i] != null)
              RecommendationFeedbackControl(
                owner: owner,
                id: answer.feedbackTargets[i]!,
              ),
          ],
          if (answer.missing.isNotEmpty)
            InformationNotice(text: l.recRankingMissing),
        ],
      ],
    );
  }
}
