import 'dart:convert';

import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_activity_provider.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/activity_inputs.dart';
import 'package:fishtactix/features/bite_index/domain/activity_request.dart';
import 'package:fishtactix/features/bite_index/domain/basin_species_filter.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/presentation/activity_gauge.dart';
import 'package:fishtactix/features/bite_index/presentation/bite_index_label.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/fishing_experience/data/experience_history_repository.dart';
import 'package:fishtactix/features/fishing_session/data/active_fishing_preferences.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:fishtactix/features/species/presentation/species_portrait.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

String _species(AppLocalizations l10n, String name) => switch (name) {
  'Esox lucius' => l10n.activityPike,
  'Perca fluviatilis' => l10n.activityPerch,
  'Rutilus rutilus' => l10n.activityRoach,
  'Abramis brama' => l10n.activityBream,
  'Lota lota' => l10n.activityBurbot,
  'Sander lucioperca' => l10n.activityZander,
  'Gymnocephalus cernua' => l10n.activityRuffe,
  'Coregonus albula' => l10n.activityVendace,
  'Salmo trutta' => l10n.activityTrout,
  'Scardinius erythrophthalmus' => l10n.activityRudd,
  'Cyprinus carpio' => l10n.activityCarp,
  'Tinca tinca' => l10n.activityTench,
  _ => name,
};
String _displaySpecies(
  AppLocalizations l10n,
  HybridBundle bundle,
  String name,
) {
  final translated = _species(l10n, name);
  return translated == name
      ? bundle.displayName(name, l10n.localeName)
      : translated;
}

/// Uses the same local/source name selection as the existing forecast UI.
String activitySpeciesLabel(
  AppLocalizations l10n,
  HybridBundle bundle,
  String name,
) => _displaySpecies(l10n, bundle, name);

String _value(double? value) => value == null ? '—' : value.toStringAsFixed(1);

/// A species-specific preview on home; no undocumented aggregate over species.
class HomeActivityIndex extends ConsumerWidget {
  const new({
    required this.waterbodyId,
    this.latitude,
    this.longitude,
    this.meanDepthM,
    this.color,
    this.textShadows,
    this.compact = false,
    super.key,
  });
  final String waterbodyId;
  final double? latitude;
  final double? longitude;
  final double? meanDepthM;
  final Color? color;
  final List<Shadow>? textShadows;
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bundle = ref.watch(hybridBundleProvider).value;
    final activity = ref
        .watch(
          waterbodyActivityProvider((
            id: waterbodyId,
            latitude: latitude,
            longitude: longitude,
            meanDepthM: meanDepthM,
          )),
        )
        .asData
        ?.value;
    final l10n = AppLocalizations.of(context);
    final value = activity?.index;
    final name = activity == null || bundle == null
        ? ''
        : _displaySpecies(l10n, bundle, activity.species);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ActivityGauge(
          index: value,
          size: compact ? 66 : 96,
          showPercent: false,
          continuousColor: true,
          color: color,
          textShadows: textShadows,
        ),
        if (name.isNotEmpty) ...[
          const SizedBox(width: 10),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SpeciesPortrait(
                    scientificName: activity?.species,
                    iconSize: compact ? 24 : 28,
                    width: compact ? 42 : 52,
                    height: compact ? 24 : 30,
                    iconColor: color,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (compact
                                  ? Theme.of(context).textTheme.titleSmall
                                  : Theme.of(context).textTheme.titleMedium)
                              ?.copyWith(
                                color: color,
                                shadows: textShadows,
                                fontWeight: FontWeight.w600,
                              ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class HybridForecastPanel extends ConsumerStatefulWidget {
  const new({
    required this.waterbodyId,
    this.latitude,
    this.longitude,
    this.meanDepthM,
    this.waterTemperatureK,
    this.weather,
    this.astronomyLongitude,
    this.showHistory = true,
    this.afterIndex,
    super.key,
  });
  final String waterbodyId;
  final double? latitude;
  final double? longitude;
  final double? meanDepthM;
  final double? waterTemperatureK;
  final ForecastFacts? weather;
  final double? astronomyLongitude;
  final bool showHistory;
  final Widget? afterIndex;
  @override
  ConsumerState<HybridForecastPanel> createState() =>
      _HybridForecastPanelState();
}

class _HybridForecastPanelState extends ConsumerState<HybridForecastPanel> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final loaded = ref.watch(hybridBundleProvider);
    final bundle = loaded.value;
    if (bundle == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            loaded.hasError
                ? l10n.activityModelFailed
                : l10n.activityModelLoading,
          ),
          if (widget.afterIndex != null) widget.afterIndex!,
        ],
      );
    }
    final owner = ref.watch(favoritesOwnerProvider);
    final target = owner == null
        ? null
        : ref.watch(fishingTargetProvider(owner)).asData?.value ??
              ref
                  .watch(homeFishingSessionProvider)
                  ?.input
                  .targetSpecies
                  ?.scientificName;
    final now = ref.watch(activityClockProvider).value;
    if (now == null) {
      return widget.afterIndex ?? const SizedBox.shrink();
    }
    final longitude = widget.longitude;
    final latitude = widget.latitude;
    final temperature = longitude == null || latitude == null
        ? ref.watch(surfaceTemperatureProvider(widget.waterbodyId)).value
        : ref
              .watch(
                sectionSurfaceTemperatureProvider((
                  id: widget.waterbodyId,
                  latitude: latitude,
                  longitude: longitude,
                )),
              )
              .value;
    final estimatedWaterTemperature = widget.waterTemperatureK == null
        ? temperature?.valueAt(now)
        : null;
    final weather =
        widget.weather ??
        (widget.longitude == null
            ? ref.watch(activityWeatherProvider(widget.waterbodyId)).value
            : null);
    final engine = bundle.experience;
    final historyFacts = owner == null || engine == null || weather == null
        ? const <String, Object?>{}
        : ref
                  .watch(
                    experienceHistoryProvider((
                      id: widget.waterbodyId,
                      latitude: widget.latitude,
                      longitude: widget.longitude ?? widget.astronomyLongitude,
                      forecast: weather,
                      now: now,
                      policy:
                          engine.json['engineering_thresholds']!
                              as Map<String, Object?>,
                    )),
                  )
                  .value ??
              const <String, Object?>{};
    final facts = activityForecastInputs(
      now,
      latitude: widget.latitude,
      longitude: widget.longitude ?? widget.astronomyLongitude,
      waterTemperatureK: widget.waterTemperatureK ?? estimatedWaterTemperature,
      meanDepthM: widget.meanDepthM,
      waterTemperatureLayer: widget.waterTemperatureK == null
          ? temperature?.json['layer'] as String?
          : null,
      forecast: weather,
      workingDepth: ref.watch(activeRigDepthProvider),
      historyFacts: historyFacts,
    );
    final history = owner == null
        ? const <ActivityCheck>[]
        : ref
                  .watch(activityChecksProvider((owner, widget.waterbodyId)))
                  .value ??
              const <ActivityCheck>[];
    final local = ref.watch(waterbodyFishProvider(widget.waterbodyId));
    final riverContext = local.value?.geographyScope == 'river_context';
    final contextLabel = riverContext
        ? l10n.activityRiverCandidate
        : l10n.activityBasinCandidate;
    final contextHeading = riverContext
        ? l10n.activityRiverSpecies
        : l10n.activityBasinSpecies;
    final contextName =
        (riverContext ? local.value?.riverName : local.value?.basinName) ?? '';
    final species = <String>{
      for (final fish in local.value?.species ?? <LocalFish>[])
        fish.scientificName,
      for (final check in history)
        if ((check.observedCount ?? 0) > 0)
          ?freshwaterAnglingName(check.species),
    };
    final basin = [
      for (final fish in local.value?.basinSpecies ?? <LocalFish>[])
        if (!species.contains(fish.scientificName))
          (name: fish.scientificName, family: fish.family),
    ];
    final result = watchActivityAssessments(
      ref,
      bundle,
      ActivityRequest(widget.waterbodyId, now, facts, [
        for (final name in species) (name: name, family: null),
        ...basin,
      ]),
    );
    final assessments =
        result.asData?.value ?? const <String, HybridAssessment>{};
    final models = species.where(assessments.containsKey).toList();
    final allBasinModels = [
      for (final fish in basin)
        if (assessments.containsKey(fish.name)) fish.name,
    ];
    final basinModels = filterBasinSpecies(
      allBasinModels,
      (name) => assessments[name]!.index,
    );
    final featured = [
      for (final name in models.isNotEmpty ? models : allBasinModels)
        (name, assessments[name]!),
    ]..sort((a, b) => (b.$2.index ?? -1).compareTo(a.$2.index ?? -1));
    final targetAssessment = assessments[target];
    final best = target == null
        ? featured.firstOrNull
        : targetAssessment == null
        ? null
        : (target, targetAssessment);
    Future<void> saveForecast(String name, HybridAssessment assessment) async {
      if (owner == null) return;
      await ref
          .read(activityChecksRepositoryProvider)
          .save(
            owner: owner,
            waterbody: widget.waterbodyId,
            species: name,
            version: bundle.version,
            at: now,
            inputs: facts,
            waterTemperatureProvenance: estimatedWaterTemperature == null
                ? null
                : temperature?.provenance,
            environmentProvenance: activityWeatherProvenance(weather, now),
            prediction: assessment,
            presenceContext: {
              'presence_scope': species.contains(name)
                  ? 'waterbody_or_personal_evidence'
                  : local.value?.geographyScope == 'river_context'
                  ? 'river_context'
                  : 'basin_context',
              'geography_id': local.value?.geographyId,
              'geography_scope': local.value?.geographyScope,
              'basin_name': local.value?.basinName,
              'basin_policy': basinEligibilityPolicy,
              if (widget.latitude != null && widget.longitude != null)
                'selected_point': {
                  'latitude': widget.latitude,
                  'longitude': widget.longitude,
                },
            },
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.activitySaved)));
      }
    }

    final nameCounts = <String, int>{};
    for (final name in [...models, ...basinModels]) {
      final label = _displaySpecies(l10n, bundle, name).toLowerCase();
      nameCounts.update(label, (count) => count + 1, ifAbsent: () => 1);
    }
    Widget speciesTile(String name, {bool regional = false}) {
      final assessment = assessments[name]!;
      final label = _displaySpecies(l10n, bundle, name);
      final subtitle = [
        if (regional) contextLabel,
        if ((nameCounts[label.toLowerCase()] ?? 0) > 1) name,
        if (assessment.index == null && assessment.invalid.isNotEmpty)
          l10n.activityNoData,
      ].join('\n');
      return ExpansionTile(
        key: ValueKey('activity-fish-$name'),
        minTileHeight: 0,
        dense: true,
        visualDensity: VisualDensity.compact,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: EdgeInsets.zero,
        onExpansionChanged: owner == null || assessment.index?.isFinite != true
            ? null
            : (_) async {
                final saved = await ref
                    .read(fishingSpeciesSuggestionsRepositoryProvider)
                    .selectTarget(owner, name);
                if (saved && context.mounted) {
                  GoRouter.maybeOf(context)?.go(AppRoutes.fishing);
                }
              },
        title: ActivitySpeciesRow(
          label: label,
          index: assessment.index,
          scientificName: name,
          subtitle: subtitle.isEmpty ? null : subtitle,
          selected: target == name,
        ),
        showTrailingIcon: false,
        children: [
          if (owner != null && assessment.index != null)
            TextButton.icon(
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(l10n.activitySave),
              onPressed: () => saveForecast(name, assessment),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              children: [
                ActivityGauge(index: best?.$2.index),
                if (best?.$2.assessedDepthM case final double depth)
                  Text(
                    l10n.activityDepthLayer(
                      MeasurementFormatter(
                        units:
                            ref.watch(displayUnitsProvider).value ??
                            const DisplayUnits(),
                        l10n: l10n,
                      ).length(depth),
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                if (best != null &&
                    best.$2.index == null &&
                    best.$2.invalid.isNotEmpty)
                  Text(l10n.activityNoData, style: theme.textTheme.bodySmall),
                if (best != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _displaySpecies(l10n, bundle, best.$1),
                    style: theme.textTheme.titleSmall,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (widget.afterIndex != null) widget.afterIndex!,
        if (local.isLoading || result.isLoading)
          const LinearProgressIndicator(),
        if (result.hasError) Text(l10n.activityModelFailed),
        for (final model in models) speciesTile(model),
        if (basinModels.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              '$contextHeading · $contextName (${basinModels.length})',
            ),
            children: [
              for (final model in basinModels)
                speciesTile(model, regional: true),
            ],
          ),
        if (widget.showHistory)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Row(
              children: [
                Expanded(child: Text(l10n.activityHistory)),
                IconButton(
                  icon: const Icon(Icons.info_outline),
                  tooltip: l10n.activityPrivacyTitle,
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(l10n.activityPrivacyTitle),
                      content: SingleChildScrollView(
                        child: Text(
                          '${l10n.activityPrivacyNote}\n\n'
                          '${l10n.activityNoChecks}',
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            MaterialLocalizations.of(context).closeButtonLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            children: [
              if (owner != null && best != null && best.$2.index != null)
                FilledButton.icon(
                  key: const ValueKey('save-current-forecast'),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: Text(
                    '${l10n.activitySave}: '
                    '${_displaySpecies(l10n, bundle, best.$1)}',
                  ),
                  onPressed: () => saveForecast(best.$1, best.$2),
                ),
              for (final check in history)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_savedLabel(l10n, bundle, check)),
                  subtitle: check.observedCount == null
                      ? null
                      : Text(
                          l10n.activityResult(
                            '${check.observedCount}',
                            '${check.durationSeconds! / 60}',
                          ),
                        ),
                  trailing: check.observedCount != null || owner == null
                      ? null
                      : IconButton(
                          tooltip: l10n.activityAddResult,
                          icon: const Icon(Icons.edit_note),
                          onPressed: () => _result(context, owner, check),
                        ),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _result(
    BuildContext context,
    String owner,
    ActivityCheck check,
  ) async {
    final l10n = AppLocalizations.of(context);
    final count = TextEditingController();
    final minutes = TextEditingController();
    final form = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.activityAddResult),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: count,
                decoration: InputDecoration(labelText: l10n.activityCount),
                keyboardType: TextInputType.number,
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  return n != null && n >= 0
                      ? null
                      : l10n.activityInvalidResult;
                },
              ),
              TextFormField(
                controller: minutes,
                decoration: InputDecoration(labelText: l10n.activityMinutes),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (v) {
                  final n = double.tryParse((v ?? '').replaceAll(',', '.'));
                  return n != null && n.isFinite && n > 0
                      ? null
                      : l10n.activityInvalidResult;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: Text(l10n.activitySaveResult),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref
          .read(activityChecksRepositoryProvider)
          .result(
            owner: owner,
            id: check.id,
            count: int.parse(count.text),
            minutes: double.parse(minutes.text.replaceAll(',', '.')),
            at: DateTime.now(),
          );
    }
    count.dispose();
    minutes.dispose();
  }
}

String _savedLabel(
  AppLocalizations l10n,
  HybridBundle bundle,
  ActivityCheck check,
) {
  final prediction = jsonDecode(check.prediction) as Map<String, Object?>;
  final time = DateFormat.Md().add_Hm().format(check.createdAt.toLocal());
  return '${_displaySpecies(l10n, bundle, check.species)} · $time · '
      '${_value((prediction['index'] as num?)?.toDouble())}';
}
