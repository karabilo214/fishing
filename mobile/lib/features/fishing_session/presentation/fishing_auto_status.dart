import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_completion_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_format.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishingAutoStatusPanel extends ConsumerWidget {
  const new({required this.owner, required this.sessionId, super.key});
  final String owner;
  final String sessionId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(mediaOwnerContextProvider);
    if (access.ownerId != owner) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final enabled = ref.watch(fishingAutoEnabledProvider(owner)).value;
    final state = ref.watch(fishingAutoUiProvider).value;
    final matching = state?.owner == owner && state?.sessionId == sessionId;
    final phase = enabled == false
        ? 'off'
        : matching
        ? state!.phase
        : 'unavailable';
    final text = switch (phase) {
      'off' => l.fishingAutoOff,
      'checking' => l.fishingAutoChecking,
      'inside' => l.fishingAutoInside,
      'waiting' => l.fishingAutoWaiting,
      'paused' => l.fishingAutoPaused,
      'completed' => l.fishingAutoCompleted,
      _ =>
        state?.reason == 'boundary_unavailable'
            ? l.fishingAutoBoundaryUnavailable
            : state?.reason == 'gps_unavailable' ||
                  state?.reason == 'invalid_fix'
            ? l.fishingAutoGpsUnavailable
            : l.fishingAutoUnavailable,
    };
    return Column(
      key: const ValueKey('fishing-auto-status'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExplanationLabel(
          label: l.fishingAutoTitle,
          message: l.fishingAutoSettingBody,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: InformationNotice(text: text),
        ),
        if (phase == 'waiting')
          if (state?.candidateAt case final DateTime time)
            Text('${l.fishingAutoCandidateLabel}: ${fishingDate(time, l)}'),
        if (phase == 'unavailable' && enabled == true)
          TextButton(
            onPressed: () => ref.read(fishingAutoCoordinatorProvider).retry(),
            child: Text(l.fishingAutoRetry),
          ),
      ],
    );
  }
}

class FishingAutoEvidencePanel extends ConsumerWidget {
  const new({required this.evidence, super.key});
  final FishingAutoCompletionEvidence evidence;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(mediaOwnerContextProvider).ownerId != evidence.ownerId) {
      return const SizedBox.shrink();
    }
    final saved = evidence;
    final l = AppLocalizations.of(context);
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l,
    );
    return Column(
      key: const ValueKey('fishing-auto-evidence'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.fishingAutoCompleted),
        Text(
          '${l.fishingAutoCandidateLabel}: '
          '${fishingDate(saved.candidateAt, l)}',
        ),
        Text(
          '${l.fishingAutoDetectedLabel}: ${fishingDate(saved.detectedAt, l)}',
        ),
        ExpansionTile(
          title: ExplanationLabel(
            label: l.fishingAutoEvidenceTitle,
            message: l.fishingAutoContourNotice,
          ),
          children: [
            AvailableText(
              '${l.fishingAutoDistanceLabel}: '
              '${format.distance(saved.distanceM)}',
            ),
            AvailableText(
              '${l.fishingAutoAccuracyLabel}: '
              '${format.length(saved.accuracyM)}',
            ),
            if (saved.sourceId == 'hydrolakes-v10') const Text('HydroLAKES'),
          ],
        ),
      ],
    );
  }
}
