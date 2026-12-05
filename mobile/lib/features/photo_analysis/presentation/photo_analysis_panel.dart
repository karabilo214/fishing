import 'dart:async';

import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/photo_analysis/data/photo_analysis_repository.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendation_feedback_control.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Results are read from SQLite. Paid requests require explicit consent.
class PhotoAnalysisPanel extends ConsumerStatefulWidget {
  const new({required this.photo, this.waterbodyId, this.casting, super.key});
  final FishingPlacePhoto photo;
  final String? waterbodyId;
  final Future<CastingPhotoInput?> Function()? casting;
  @override
  ConsumerState<PhotoAnalysisPanel> createState() => _PhotoAnalysisPanelState();
}

class _PhotoAnalysisPanelState extends ConsumerState<PhotoAnalysisPanel> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  Timer? timer;
  bool busy = false;
  bool get current =>
      mounted &&
      widget.photo.ownerId == access.ownerId &&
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
          ref.read(photoAnalysesProvider(widget.photo.ownerId)).asData?.value ??
          [];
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

  bool matches(SavedPlacePhotoAnalysis saved) =>
      saved.photoLinkId == widget.photo.id &&
      saved.photoLinkVersion == widget.photo.version &&
      saved.localSha256 == widget.photo.localProcessedSha256 &&
      saved.sessionId == widget.photo.sessionId &&
      saved.waterbodyId == widget.waterbodyId &&
      saved.mediaId == widget.photo.mediaId;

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

  Future<bool> consent({bool recover = false}) async {
    final l = AppLocalizations.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(recover ? l.recognitionRecover : l.recognitionConsent),
            content: SingleChildScrollView(
              child: Text(
                '${recover ? l.recognitionRecoverConsent : l.recognitionCost}'
                '\n\n${l.photoAnalysisDisclosure}',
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
    final verified = ref.watch(
      photoAnalysisAllowedProvider(widget.photo.ownerId),
    );
    if (verified.asData?.value != true) return gate();
    final owner = widget.photo.ownerId;
    final records = ref.watch(photoAnalysesProvider(owner)).asData?.value ?? [];
    final assets = ref.watch(mediaAssetsProvider(owner)).asData?.value ?? [];
    final asset = assets
        .where((a) => a.ownerId == owner && a.id == widget.photo.mediaId)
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
        asset.processed?.sha256 == widget.photo.localProcessedSha256 &&
        source != null;
    final sourceUnavailable =
        asset == null ||
        asset.remoteDeleted ||
        asset.processed?.sha256 != widget.photo.localProcessedSha256;
    final saved = records
        .where(
          (s) =>
              matches(s) &&
              s.language == l.localeName.split('_').first &&
              s.sourceSha256 == source,
        )
        .firstOrNull;
    final answer = ready ? saved?.answer : null;
    final repo = ref.read(photoAnalysisRepositoryProvider);
    String findingText(PlacePhotoFinding finding) {
      return [
        finding.text,
        if (finding.confidence != null)
          l.recConfidence(finding.confidence.toString()),
      ].join('\n');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.recognitionCost, style: Theme.of(context).textTheme.bodySmall),
        if (!ready) ...[
          Text(
            sourceUnavailable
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
                          .enqueueUpload(owner, widget.photo.mediaId),
                    ),
              child: Text(l.mediaUpload),
            ),
        ],
        OutlinedButton.icon(
          key: const ValueKey('fishing-place-analyze'),
          onPressed: busy || !ready || saved?.pending == true
              ? null
              : () async {
                  if (await consent() && current) {
                    await action(() async {
                      final photo = widget.photo;
                      final waterbody = widget.waterbodyId;
                      final casting = await widget.casting?.call();
                      if (!current ||
                          widget.photo.id != photo.id ||
                          widget.photo.version != photo.version ||
                          widget.waterbodyId != waterbody) {
                        return;
                      }
                      await repo.start(
                        photo,
                        l.localeName.split('_').first,
                        waterbodyId: waterbody,
                        casting: casting,
                      );
                    });
                  }
                },
          icon: const Icon(Icons.auto_awesome_outlined),
          label: Text(l.fishingPlaceAnalyze),
        ),
        if (busy) const LinearProgressIndicator(),
        if (saved != null) ...[
          if (saved.phase == 'uncertain') Text(l.recognitionUncertain),
          if (saved.errorCode == 'recognition_source_unavailable')
            Text(l.recognitionSourceUnavailable),
          if (saved.errorCode == 'quota_exhausted') Text(l.recQuotaExhausted),
          if (saved.phase == 'failed') Text(l.recServiceUnavailable),
          if (saved.pending && saved.phase != 'uncertain')
            Text(l.recognitionPending),
          if (saved.phase == 'uncertain')
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (await consent(recover: true) && current) {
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
          Text(l.recognitionSaved),
          Text(
            DateFormat.yMd(l.localeName)
                .add_jm()
                .format(answer.checkedAt.toLocal()),
          ),
          Text(
            l.photoAnalysisFrameNotice,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (answer.status == 'unavailable') Text(l.recServiceUnavailable),
          if (answer.warnings.isNotEmpty) Text(l.recognitionWarning),
          for (final kind in ['observation', 'assumption'])
            if (answer.findings.any((f) => f.kind == kind)) ...[
              const SizedBox(height: 8),
              Text(
                kind == 'observation'
                    ? l.photoAnalysisObservations
                    : l.photoAnalysisAssumptions,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final finding in answer.findings.where(
                (f) => f.kind == kind,
              ))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(finding.cells.join(', ')),
                  subtitle: Text(findingText(finding)),
                ),
            ],
          for (var i = 0; i < answer.advice.length; i++) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(answer.advice[i].title),
              subtitle: Text(
                [
                  answer.advice[i].reason,
                  ...answer.advice[i].warnings,
                ].join('\n'),
              ),
            ),
            if (i < answer.feedbackTargets.length &&
                answer.feedbackTargets[i] != null)
              RecommendationFeedbackControl(
                owner: owner,
                id: answer.feedbackTargets[i]!,
              ),
          ],
          if (answer.missing.isNotEmpty) Text(l.recRankingMissing),
        ],
      ],
    );
  }
}
