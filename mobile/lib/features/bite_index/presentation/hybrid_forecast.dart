import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/presentation/bite_index_label.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

String _value(double? value) => value == null ? '—' : value.toStringAsFixed(1);

/// A species-specific preview on home; no undocumented aggregate over species.
class HomeActivityIndex extends ConsumerWidget {
  const new({
    required this.waterbodyId,
    this.latitude,
    this.meanDepthM,
    this.color,
    super.key,
  });
  final String waterbodyId;
  final double? latitude;
  final double? meanDepthM;
  final Color? color;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bundle = ref.watch(hybridBundleProvider).value;
    final now = ref.watch(activityClockProvider).value ?? DateTime.now();
    final fish = ref.watch(waterbodyFishProvider(waterbodyId)).value;
    final nowFacts = currentActivityFacts(
      now,
      latitude: latitude,
      meanDepthM: meanDepthM,
    );
    final confirmed = fish?.species ?? <LocalFish>[];
    final regional =
        confirmed.isEmpty && (fish?.basinSpecies.isNotEmpty ?? false);
    final candidates = [
      for (final fish
          in regional ? fish?.basinSpecies ?? <LocalFish>[] : confirmed)
        if (bundle?.modelFor(fish.scientificName, family: fish.family)
            case final model?)
          (model, model.assess(now, nowFacts)),
    ]..sort((a, b) => (b.$2.index ?? -1).compareTo(a.$2.index ?? -1));
    final best = candidates.firstOrNull;
    final assessment = best?.$2;
    final l10n = AppLocalizations.of(context);
    final label = regional
        ? l10n.activityBasinCandidate
        : l10n.activityExperimental;
    final speciesLabel = best == null
        ? l10n.activityNoData
        : _displaySpecies(l10n, bundle!, best.$1.species);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$speciesLabel · $label',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
        if (assessment?.index == null)
          Text('—', style: TextStyle(color: color))
        else
          BiteIndexLabel(index: assessment!.index, color: color),
      ],
    );
  }
}

class HybridForecastPanel extends ConsumerStatefulWidget {
  const new({
    required this.waterbodyId,
    this.latitude,
    this.meanDepthM,
    super.key,
  });
  final String waterbodyId;
  final double? latitude;
  final double? meanDepthM;
  @override
  ConsumerState<HybridForecastPanel> createState() =>
      _HybridForecastPanelState();
}

class _HybridForecastPanelState extends ConsumerState<HybridForecastPanel> {
  double? _waterK;
  bool _invalidTemperature = false;
  final _selected = <String>{};

  @override
  void didUpdateWidget(covariant HybridForecastPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.waterbodyId != widget.waterbodyId) {
      _selected.clear();
      _waterK = null;
      _invalidTemperature = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final loaded = ref.watch(hybridBundleProvider);
    final bundle = loaded.value;
    if (bundle == null) {
      return Text(
        loaded.hasError ? l10n.activityModelFailed : l10n.activityModelLoading,
      );
    }
    final owner = ref.watch(favoritesOwnerProvider);
    final now = ref.watch(activityClockProvider).value ?? DateTime.now();
    final facts = currentActivityFacts(
      now,
      latitude: widget.latitude,
      waterTemperatureK: _waterK,
      meanDepthM: widget.meanDepthM,
    );
    final history = owner == null
        ? const <ActivityCheck>[]
        : ref
                  .watch(activityChecksProvider((owner, widget.waterbodyId)))
                  .value ??
              const <ActivityCheck>[];
    final local = ref.watch(waterbodyFishProvider(widget.waterbodyId));
    final species = <String>{
      ..._selected,
      for (final fish in local.value?.species ?? <LocalFish>[])
        fish.scientificName,
      for (final check in history)
        if ((check.observedCount ?? 0) > 0) check.species,
    };
    final models = [for (final name in species) ?bundle.modelFor(name)];
    final basinModels = [
      for (final fish in local.value?.basinSpecies ?? <LocalFish>[])
        if (!species.contains(fish.scientificName))
          ?bundle.modelFor(fish.scientificName, family: fish.family),
    ];
    Widget speciesTile(HybridActivityModel model, {bool regional = false}) {
      return Builder(
        builder: (context) {
          final assessment = model.assess(now, facts);
          return ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              '${_displaySpecies(l10n, bundle, model.species)} · '
              '${model.species}',
            ),
            trailing: BiteIndexLabel(index: assessment.index, compact: true),
            subtitle: Text(
              regional
                  ? l10n.activityBasinCandidate
                  : _selected.contains(model.species)
                  ? l10n.activitySelectedTarget
                  : assessment.outside.isNotEmpty
                  ? l10n.activityOutside
                  : l10n.activityCoverage(
                      '${_knownCount(l10n, assessment)}',
                      '${_inputCount(l10n, assessment)}',
                    ),
            ),
            children: [
              Text(
                l10n.activityCoverage(
                  '${_knownCount(l10n, assessment)}',
                  '${_inputCount(l10n, assessment)}',
                ),
              ),
              Text(
                l10n.activityBranches(
                  _value(assessment.branchIndices['biology']),
                  _value(assessment.branchIndices['neural']),
                  _value(assessment.branchIndices['fusion']),
                ),
              ),
              Text(
                l10n.activityKnown(
                  assessment.known
                      .map((f) => _factor(l10n, f))
                      .toSet()
                      .join(', '),
                ),
              ),
              Text(
                l10n.activityMissing(
                  assessment.missing.map((f) => _factor(l10n, f)).join(', '),
                ),
              ),
              Text(
                l10n.activityTraining(
                  '${model.trainingRows}',
                  bundle.version.substring(0, 8),
                ),
              ),
              if (regional) Text(l10n.activityBasinExplanation),
              if (_selected.contains(model.species))
                Text(l10n.activitySelectedTarget),
              if (model.json['direct_species_support'] == 0)
                Text(l10n.activityTransferred),
              for (final fish in [
                ...?local.value?.species,
                ...?local.value?.basinSpecies,
              ])
                if (fish.scientificName == model.species)
                  for (final evidence in fish.evidence)
                    SelectableText(
                      '${evidence['attribution'] ?? 'GBIF'} · '
                      '${evidence['date'] ?? ''}\n'
                      '${evidence['source_url'] ?? evidence['url'] ?? ''}',
                    ),
              const SizedBox(height: 8),
              _Validation(bundle: bundle, model: model),
              if (owner != null && assessment.index != null)
                TextButton.icon(
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: Text(l10n.activitySave),
                  onPressed: () async {
                    await ref
                        .read(activityChecksRepositoryProvider)
                        .save(
                          owner: owner,
                          waterbody: widget.waterbodyId,
                          species: model.species,
                          version: bundle.version,
                          at: now,
                          inputs: facts,
                          prediction: assessment,
                        );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.activitySaved)),
                      );
                    }
                  },
                ),
            ],
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.activityExperimental, style: theme.textTheme.titleMedium),
        TextField(
          key: ValueKey('activity-water-temperature-${widget.waterbodyId}'),
          decoration: InputDecoration(
            labelText: l10n.activityTemperature,
            errorText: _invalidTemperature
                ? l10n.activityTemperatureInvalid
                : null,
          ),
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          onSubmitted: (value) {
            final c = double.tryParse(value.replaceAll(',', '.'));
            setState(() {
              _invalidTemperature =
                  value.isNotEmpty &&
                  (c == null || !c.isFinite || c <= -273.15);
              if (!_invalidTemperature) _waterK = c == null ? null : c + 273.15;
            });
          },
        ),
        if (local.isLoading) const LinearProgressIndicator(),
        if (species.isEmpty) Text(l10n.activityLocalUnknown),
        TextButton.icon(
          icon: const Icon(Icons.search),
          label: Text(l10n.activitySelectSpecies),
          onPressed: () async {
            final selected = await showDialog<String>(
              context: context,
              builder: (context) => _SpeciesPicker(bundle: bundle),
            );
            if (mounted && selected != null) {
              setState(() => _selected.add(selected));
            }
          },
        ),
        for (final model in models) speciesTile(model),
        if (basinModels.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              '${l10n.activityBasinSpecies} · '
              '${local.value?.basinName ?? ''} (${basinModels.length})',
            ),
            subtitle: Text(l10n.activityBasinExplanation),
            children: [
              for (final model in basinModels)
                speciesTile(model, regional: true),
            ],
          ),
        Text(l10n.activityUnused, style: theme.textTheme.bodySmall),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(l10n.activityHistory),
          children: [
            Text(l10n.activityFeedbackNote, style: theme.textTheme.bodySmall),
            if (history.isEmpty) Text(l10n.activityNoChecks),
            for (final check in history)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_savedLabel(l10n, check)),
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

class _Validation extends StatelessWidget {
  const new({required this.bundle, required this.model});
  final HybridBundle bundle;
  final HybridActivityModel model;
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.activityValidation,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(l10n.activityLevels),
        for (final validation in bundle.validation(
          model.json['cohort']! as String,
        ))
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Builder(
              builder: (context) {
                final metrics = validation['metrics']! as Map<String, Object?>;
                final predicted =
                    metrics['predicted_level']! as Map<String, Object?>;
                final baseline =
                    metrics['typical_level']! as Map<String, Object?>;
                return Text(
                  l10n.activityValidationLine(
                    validation['scheme'] == 'unseen_waterbody'
                        ? l10n.activityNewLakes
                        : l10n.activityFuture,
                    '${predicted['observations']}',
                    _error(predicted['mean_absolute_level_error']),
                    _error(baseline['mean_absolute_level_error']),
                  ),
                );
              },
            ),
            children: [
              for (final raw in validation['records']! as List<Object?>)
                Builder(
                  builder: (context) {
                    final r = raw! as Map<String, Object?>;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _waterbodyName(r['waterbody'] ?? r['scientific_name']),
                      ),
                      subtitle: Text(
                        l10n.activityObserved(
                          '${(r['observed_level']! as int) + 1}/5',
                          _level(r['predicted_level']),
                          _value((r['index'] as num?)?.toDouble()),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }
}

String _factor(AppLocalizations l10n, String key) => switch (key) {
  'season_sin' || 'season_cos' => l10n.activityFactorSeason,
  'moon_illuminated_fraction' => l10n.activityFactorMoon,
  'day_length' => l10n.activityFactorDaylight,
  'water_temperature' => l10n.activityFactorWater,
  'ice_thickness' => l10n.activityFactorIce,
  'snow_thickness' => l10n.activityFactorSnow,
  'secchi_depth' => l10n.activityFactorClarity,
  'bottom_oxygen_saturation' => l10n.activityFactorOxygen,
  'pike_density' || 'gillnet_reference_npue' => l10n.activityFactorStock,
  'time_sin' || 'time_cos' || 'session_midpoint' => l10n.activityFactorTime,
  'boat' => l10n.activityFactorBoat,
  'waterbody_mean_depth_m' ||
  'historical_waterbody_mean_depth' => l10n.activityFactorDepth,
  _ => l10n.activityNoData,
};

int _knownCount(AppLocalizations l10n, HybridAssessment a) =>
    a.known.map((f) => _factor(l10n, f)).toSet().length;
int _inputCount(AppLocalizations l10n, HybridAssessment a) =>
    {...a.known, ...a.missing}.map((f) => _factor(l10n, f)).toSet().length;
String _level(Object? raw) => '${((raw! as num).round() + 1).clamp(1, 5)}/5';
String _savedLabel(AppLocalizations l10n, ActivityCheck check) {
  final prediction = jsonDecode(check.prediction) as Map<String, Object?>;
  final time = DateFormat.Md().add_Hm().format(check.createdAt.toLocal());
  return '${_species(l10n, check.species)} · $time · '
      '${_value((prediction['index'] as num?)?.toDouble())}';
}

String _error(Object? value) => (value! as num).toStringAsFixed(2);

String _waterbodyName(Object? value) {
  if (value is! String) {
    return '—';
  }
  final parts = value.split(':');
  return parts.length > 1 ? parts.skip(1).join(' · ') : value;
}

class _SpeciesPicker extends StatefulWidget {
  const new({required this.bundle});
  final HybridBundle bundle;
  @override
  State<_SpeciesPicker> createState() => _SpeciesPickerState();
}

class _SpeciesPickerState extends State<_SpeciesPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final taxa = widget.bundle.json['taxa']! as Map<String, Object?>;
    final found = query.trim().length < 2
        ? <String>[]
        : taxa.keys
              .where(
                (name) => '$name ${_displaySpecies(l10n, widget.bundle, name)}'
                    .toLowerCase()
                    .contains(query.toLowerCase().trim()),
              )
              .take(40)
              .toList();
    return AlertDialog(
      title: Text(l10n.activitySelectSpecies),
      content: SizedBox(
        width: 400,
        height: 400,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              onChanged: (v) => setState(() => query = v),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final name in found)
                    ListTile(
                      title: Text(_displaySpecies(l10n, widget.bundle, name)),
                      subtitle: Text(name),
                      onTap: () => Navigator.pop(context, name),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
