import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class CatchAiPicker extends ConsumerStatefulWidget {
  const new({required this.owner, super.key});
  final String owner;
  @override
  ConsumerState<CatchAiPicker> createState() => _CatchAiPickerState();
}

class _CatchAiPickerState extends ConsumerState<CatchAiPicker> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  bool busy = false;
  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == widget.owner &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;

  Future<void> choose(String id) async {
    if (!current || busy) return;
    final l = AppLocalizations.of(context);
    setState(() => busy = true);
    try {
      final selection = await ref
          .read(catchRepositoryProvider)
          .prepareRecognition(widget.owner, id);
      if (!mounted || !current) return;
      if (selection == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.fishingCatchReferencesUnavailable)),
        );
        return;
      }
      final apply = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l.fishingCatchAi),
          content: SingleChildScrollView(
            child: CatchAiEstimates(snapshot: selection.snapshot),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.tackleCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.fishingCatchApplyAi),
            ),
          ],
        ),
      );
      if (mounted && current && apply == true) {
        Navigator.pop(context, selection);
      }
    } on Object {
      if (mounted && current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.fishingCatchReferencesUnavailable)),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mediaOwnerContextProvider);
    final l = AppLocalizations.of(context);
    if (!mounted || !current) {
      return Scaffold(body: Center(child: AvailableText(l.noData)));
    }
    final records = ref.watch(fishRecognitionsProvider(widget.owner));
    return Scaffold(
      appBar: AppBar(title: Text(l.fishingCatchChooseAi)),
      body: records.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(child: Text(l.fishingSaveFailed)),
        data: (all) {
          final ready = all
              .where((record) => record.phase == 'succeeded')
              .toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(l.fishingCatchAiNotice),
              if (ready.isEmpty) Text(l.fishingCatchNoAi),
              for (final record in ready)
                ListTile(
                  title: AvailableText(
                    record.answer?.raw['identification'] is Map
                        ? ((record.answer!.raw['identification']!
                                      as Map)['scientific_name']
                                  as String?) ??
                              l.noData
                        : l.noData,
                  ),
                  subtitle: Text(
                    DateFormat.yMd(l.localeName).add_Hm().format(
                      DateTime.parse(record.result!['checked_at']! as String)
                          .toLocal(),
                    ),
                  ),
                  onTap: busy ? null : () => choose(record.id),
                ),
            ],
          );
        },
      ),
    );
  }
}

class CatchAiEstimates extends ConsumerWidget {
  const new({required this.snapshot, this.inlineExplanation = true, super.key});
  final CatchAiSnapshot snapshot;
  final bool inlineExplanation;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l,
    );
    final numbers = NumberFormat.decimalPattern(l.localeName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (inlineExplanation) Text(l.fishingCatchAiNotice),
        if (snapshot.data['identification'] case final Map<String, Object?> id)
          Text(id['scientific_name']! as String),
        if (snapshot.data['reviewed_species']
            case final Map<String, Object?> review) ...[
          Text(l.fishRecognitionConfirmed),
          Text(review['scientific_name']! as String),
        ],
        Text(l.fishRecognitionUnknownLegality),
        for (final length in [true, false]) ...[
          Text(
            length
                ? l.fishRecognitionEstimatedLength
                : l.fishRecognitionEstimatedWeight,
          ),
          Builder(
            builder: (context) {
              final range = length
                  ? snapshot.lengthRange
                  : snapshot.weightRange;
              if (range == null) return AvailableText(l.noData);
              final lower = (range[length ? 'lower_m' : 'lower_kg']! as num)
                  .toDouble();
              final upper = (range[length ? 'upper_m' : 'upper_kg']! as num)
                  .toDouble();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AvailableText(
                    length
                        ? '${format.length(lower)} – ${format.length(upper)}'
                        : '${format.weight(lower)} – ${format.weight(upper)}',
                  ),
                  AvailableText(
                    l.recConfidence(
                      range['confidence'] == null
                          ? l.noData
                          : numbers.format(range['confidence']),
                    ),
                  ),
                  if (range['reason'] case final String reason) Text(reason),
                ],
              );
            },
          ),
        ],
        ExpansionTile(
          title: Text(l.speciesSources),
          children: [
            Text(
              DateFormat.yMd(l.localeName)
                  .add_Hm()
                  .format(snapshot.checkedAt.toLocal()),
            ),
            Text(snapshot.taskVersion),
            Text(snapshot.recognitionId),
            Text(snapshot.mediaId),
            Text(snapshot.sourceSha256),
          ],
        ),
      ],
    );
  }
}
