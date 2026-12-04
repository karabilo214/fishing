import 'dart:io';

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/catches/presentation/catch_ai_picker.dart';
import 'package:fishtactix/features/catches/presentation/catch_detail_editor.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_summary_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_summary.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_auto_status.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_format.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_target_label.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/no_bite/presentation/no_bite_panel.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class FishingSummaryPanel extends ConsumerStatefulWidget {
  const new({required this.owner, required this.sessionId, super.key});
  final String owner;
  final String sessionId;
  @override
  ConsumerState<FishingSummaryPanel> createState() => _SummaryState();
}

class _SummaryState extends ConsumerState<FishingSummaryPanel> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == widget.owner &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;

  Future<void> openCatch(String eventId) async {
    if (!current) return;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CatchDetailEditor(
          owner: widget.owner,
          sessionId: widget.sessionId,
          eventId: eventId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mediaOwnerContextProvider);
    if (!current) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final saved = ref.watch(
      fishingSessionSummaryProvider((
        owner: widget.owner,
        id: widget.sessionId,
      )),
    );
    return saved.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Text(l.fishingSaveFailed),
      data: (summary) =>
          summary == null ? const SizedBox.shrink() : content(summary, l),
    );
  }

  Widget content(FishingSessionSummary summary, AppLocalizations l) {
    final number = NumberFormat.decimalPattern(l.localeName);
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l,
    );
    Widget count(String label, int value) =>
        Text('$label: ${number.format(value)}');
    Widget open(String eventId) => TextButton(
      onPressed: () => openCatch(eventId),
      child: Text(l.fishingSummaryOpenCatch),
    );
    final outcomes = summary.explicitOutcomes;
    final quantitySubtotal = summary.knownQuantitySum == 0
        ? l.fishingSummaryNotReported
        : number.format(summary.knownQuantitySum);
    return Column(
      key: const ValueKey('fishing-summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NoBitePanel(session: summary.session),
        ExplanationLabel(
          label: l.fishingSummaryTitle,
          message:
              '${l.fishingSummaryCompleteness}\n\n'
              '${l.fishingSummaryInitialConditions}',
          style: Theme.of(context).textTheme.headlineSmall,
          buttonKey: const ValueKey('fishing-summary-help'),
        ),
        if (summary.completionEvidenceUnavailable)
          Text(l.fishingAutoEvidenceUnavailable),
        if (summary.completionEvidence case final evidence?)
          FishingAutoEvidencePanel(evidence: evidence),
        if (summary.durationSeconds case final int seconds)
          ExplanationLabel(
            label: l.fishingDuration(
              '${seconds ~/ 3600}',
              '${seconds % 3600 ~/ 60}',
              '${seconds % 60}',
            ),
            message: l.fishingSummaryDurationNotice,
            buttonKey: const ValueKey('fishing-summary-duration-help'),
          ),
        ExplanationLabel(
          label: l.fishingSummaryMarks,
          message: l.fishingSummaryBiteNotice,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(l.fishingEventBiteMarks(number.format(summary.biteMarks))),
        Text(l.fishingEventCatchMarks(number.format(summary.catchMarks))),
        count(l.fishingSummaryDirectBites, summary.directBiteMarks),
        count(l.fishingSummaryLateEntries, summary.lateCatchMarks),
        Text('${l.fishingSummaryKnownQuantity}: $quantitySubtotal'),
        count(
          l.fishingSummaryUnknownQuantity,
          summary.unknownQuantityCatchCount,
        ),
        ExpansionTile(
          key: const ValueKey('fishing-summary-outcomes'),
          title: Text(l.fishingSummaryExplicitOutcomes),
          children: [
            if (outcomes == null)
              Text(l.fishingSummaryNotReported)
            else ...[
              count(l.fishingCatchRetained, outcomes.retained),
              count(l.fishingCatchReleased, outcomes.released),
              count(l.fishingCatchUnknownOutcome, outcomes.unknown),
            ],
            count(
              l.fishingSummaryMissingOutcomes,
              summary.missingOutcomesCatchCount,
            ),
          ],
        ),
        ExpansionTile(
          key: const ValueKey('fishing-summary-actions'),
          title: ExplanationLabel(
            label: l.fishingSummaryActions,
            message: l.fishingSummaryActionNotice,
          ),
          children: [
            count(l.fishingSummaryBaitChanges, summary.baitChangeMarks),
            count(l.fishingSummaryPointChanges, summary.pointChangeMarks),
          ],
        ),
        ExpansionTile(
          key: const ValueKey('fishing-summary-groups'),
          title: Text(l.fishingCatchGroupWeight),
          children: [
            if (summary.groupWeights.isEmpty) Text(l.fishingSummaryNotReported),
            for (final group in summary.groupWeights)
              Column(
                children: [
                  AvailableText(format.weight(group.weightKg)),
                  open(group.eventId),
                ],
              ),
          ],
        ),
        ExpansionTile(
          key: const ValueKey('fishing-summary-individuals'),
          title: Text(l.fishingCatchActual),
          children: [
            if (summary.individualActuals.isEmpty)
              Text(l.fishingSummaryNotReported),
            for (final row in summary.individualActuals)
              Card(
                key: ValueKey(row.actual.id),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      AvailableText(
                        '${l.fishingCatchLength}: '
                        '${format.length(row.actual.actualLengthM)}',
                      ),
                      if (row.actual.lengthType case final String type)
                        Text(type),
                      AvailableText(
                        '${l.fishingCatchWeight}: '
                        '${format.weight(row.actual.actualWeightKg)}',
                      ),
                      open(row.eventId),
                    ],
                  ),
                ),
              ),
          ],
        ),
        ExpansionTile(
          key: const ValueKey('fishing-summary-ai'),
          title: ExplanationLabel(
            label: l.fishingCatchAi,
            message: l.fishingCatchAiNotice,
          ),
          children: [
            if (summary.aiSnapshots.isEmpty) Text(l.fishingCatchNoAi),
            for (final ai in summary.aiSnapshots)
              Column(
                children: [
                  CatchAiEstimates(
                    snapshot: ai.snapshot,
                    inlineExplanation: false,
                  ),
                  open(ai.eventId),
                ],
              ),
          ],
        ),
        ExpansionTile(
          key: const ValueKey('fishing-summary-catches'),
          title: Text(l.fishingSummaryCatchCards),
          children: [
            if (summary.records.isEmpty) Text(l.fishingSummaryNoCatchMarks),
            for (final record in summary.records) recordCard(record, l, number),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget recordCard(
    FishingCatchSummaryRecord record,
    AppLocalizations l,
    NumberFormat number,
  ) {
    final species = record.details?.input.species;
    final quantityLabel = record.quantity == null
        ? l.fishingSummaryNotReported
        : number.format(record.quantity);
    final timeLabel = record.caughtAt == null
        ? l.fishingSummaryNotReported
        : fishingDate(record.caughtAt!, l);
    final selection =
        species?.speciesId == null || species?.catalogueVersion == null
        ? null
        : SpeciesSelection(
            speciesId: species!.speciesId!,
            scientificName: species.scientificName,
            catalogVersion: species.catalogueVersion!,
          );
    return Card(
      key: ValueKey('fishing-summary-catch-${record.eventId}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (selection != null)
              FishingTargetLabel(selection: selection)
            else
              Text(species?.scientificName ?? l.fishingCatchUnknown),
            Text('${l.fishingCatchQuantity}: $quantityLabel'),
            if (record.lateEntry) Text(l.fishingSummaryLateEntry),
            Text('${l.fishingCatchCaughtAt}: $timeLabel'),
            for (final tackle in record.tackleSnapshots)
              Text('${l.fishingCatchTackle}: ${tackle['name']}'),
            if (record.photoIds.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in record.photoIds)
                    _SummaryPhoto(
                      owner: widget.owner,
                      mediaId: id,
                      binding: record.photoBindings
                          .where((binding) => binding.mediaId == id)
                          .firstOrNull,
                      open: () => openCatch(record.eventId),
                    ),
                ],
              ),
            TextButton(
              onPressed: () => openCatch(record.eventId),
              child: Text(l.fishingSummaryOpenCatch),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryPhoto extends ConsumerWidget {
  const new({
    required this.owner,
    required this.mediaId,
    required this.binding,
    required this.open,
  });
  final String owner;
  final String mediaId;
  final CatchPhotoBinding? binding;
  final VoidCallback open;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(mediaOwnerContextProvider);
    final l = AppLocalizations.of(context);
    if (access.ownerId != owner) return const SizedBox.shrink();
    final assets = ref.watch(mediaAssetsProvider(owner)).value;
    final asset = assets?.where((row) => row.id == mediaId).firstOrNull;
    final expectedSource = binding?.localProcessedSha256;
    final available =
        expectedSource != null &&
        asset != null &&
        asset.ownerId == owner &&
        asset.state == MediaAssetState.ready &&
        !asset.remoteDeleted &&
        asset.processed?.sha256 == expectedSource;
    final thumbnail = available ? asset.thumbnail : null;
    final fallback = Text(l.tacklePhotoUnavailable);
    return SizedBox(
      width: 144,
      child: TextButton(
        onPressed: open,
        child: Column(
          children: [
            if (thumbnail == null)
              fallback
            else
              FutureBuilder<File>(
                key: ValueKey(thumbnail.path),
                future: ref
                    .read(mediaRepositoryProvider)
                    .files
                    .resolve(thumbnail.path),
                builder: (context, snapshot) => snapshot.data == null
                    ? fallback
                    : Image.file(
                        snapshot.data!,
                        height: 96,
                        width: 128,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => fallback,
                      ),
              ),
            Text(l.fishingSummaryOpenCatch),
          ],
        ),
      ),
    );
  }
}
