// Localized declarative widgets retain readable formatter layout.
// ignore_for_file: lines_longer_than_80_chars
// Localized declarative forms retain readable widget layout.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/fish_recognition/domain/fish_recognition.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/species/presentation/species_screen.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_photo_picker.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class FishRecognitionScreen extends ConsumerStatefulWidget {
  const new({super.key});
  @override
  ConsumerState<FishRecognitionScreen> createState() => _FishState();
}

class _FishState extends ConsumerState<FishRecognitionScreen> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  final description = TextEditingController();
  final reference = TextEditingController();
  String? mediaId;
  String? requestId;
  bool busy = false;
  Timer? timer;
  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch &&
      ref.read(mediaOwnerContextProvider).cloudAllowed;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (current && !busy && requestId != null) {
        final records = ref
            .read(fishRecognitionsProvider(access.ownerId!))
            .asData
            ?.value;
        final saved = records?.where((s) => s.id == requestId).firstOrNull;
        if (saved != null && saved.pending && saved.operationId != null) {
          unawaited(
            ref
                .read(fishRecognitionRepositoryProvider)
                .poll(saved.owner, saved.id),
          );
        }
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    description.dispose();
    reference.dispose();
    super.dispose();
  }

  Future<void> action(Future<void> Function() fn) async {
    if (busy || !current) return;
    setState(() => busy = true);
    try {
      await fn();
    } on Object {
      if (mounted && current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).fishRecognitionUnavailable,
            ),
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
          builder: (c) => AlertDialog(
            title: Text(recover ? l.recognitionRecover : l.recognitionConsent),
            content: SingleChildScrollView(
              child: Text(
                '${recover ? l.recognitionRecoverConsent : l.recognitionCost}\n\n${l.fishRecognitionDisclosure}',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(l.tackleCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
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
    final owner = ref.watch(fishRecognitionOwnerProvider);
    ref.watch(mediaOwnerContextProvider);
    if (owner == null || !current) {
      return Scaffold(
        appBar: AppBar(title: Text(l.fishRecognitionTitle)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            OutlinedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const SpeciesScreen()),
              ),
              child: Text(l.fishRecognitionChooseSpecies),
            ),
            const SizedBox(height: 12),
            ActionWithExplanation(
              label: l.recognitionSignIn,
              message: l.fishRecognitionGate,
              onPressed: () => context.push<void>('/login'),
            ),
          ],
        ),
      );
    }
    final records =
        ref.watch(fishRecognitionsProvider(owner)).asData?.value ?? [];
    final saved = records.where((s) => s.id == requestId).firstOrNull;
    final assets = ref.watch(mediaAssetsProvider(owner)).asData?.value ?? [];
    final asset = assets.where((a) => a.id == mediaId).firstOrNull;
    final ready = asset?.remote != null && asset?.remoteDeleted == false;
    final repo = ref.read(fishRecognitionRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.fishRecognitionTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l.fishRecognitionPhotoHint),
          const SizedBox(height: 12),
          InformationNotice(text: l.fishRecognitionRangeNotice),
          OutlinedButton(
            onPressed: busy
                ? null
                : () async {
                    final ids = await Navigator.push<List<String>>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TacklePhotoPicker(
                          selected: mediaId == null ? [] : [mediaId!],
                          singleSelection: true,
                          purpose: MediaPurpose.fish,
                        ),
                      ),
                    );
                    if (current && ids != null) {
                      setState(() {
                        mediaId = ids.singleOrNull;
                        requestId = null;
                      });
                    }
                  },
            child: Text(l.recognitionChoose),
          ),
          if (asset?.thumbnail != null)
            FutureBuilder<File>(
              future: ref
                  .read(mediaRepositoryProvider)
                  .files
                  .resolve(asset!.thumbnail!.path),
              builder: (context, snapshot) => snapshot.data == null
                  ? const SizedBox.shrink()
                  : Image.file(
                      snapshot.data!,
                      height: 140,
                      errorBuilder: (_, _, _) => AvailableText(l.noData),
                    ),
            ),
          TextField(
            controller: description,
            maxLength: 255,
            decoration: InputDecoration(
              labelText: l.fishRecognitionReferenceDescription,
            ),
          ),
          TextField(
            controller: reference,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText:
                  '${l.fishRecognitionReferenceLength} (${(ref.watch(displayUnitsProvider).asData?.value ?? const DisplayUnits()).length})',
            ),
          ),
          if (mediaId != null && !ready) ...[
            Text(l.recognitionUploadFirst),
            FilledButton(
              onPressed: busy || asset == null || asset.remoteDeleted
                  ? null
                  : () => action(
                      () => ref
                          .read(mediaRepositoryProvider)
                          .enqueueUpload(owner, mediaId!),
                    ),
              child: Text(l.mediaUpload),
            ),
          ],
          FilledButton(
            key: const ValueKey('fish-recognition-start'),
            onPressed: busy || !ready || saved?.pending == true
                ? null
                : () async {
                    FishReference? scale;
                    final text = description.text.trim();
                    final number = reference.text.trim();
                    if (text.isNotEmpty || number.isNotEmpty) {
                      final value = double.tryParse(
                        number.replaceAll(',', '.'),
                      );
                      if (text.isEmpty ||
                          value == null ||
                          !value.isFinite ||
                          value <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l.fishRecognitionInvalidMeasurement),
                          ),
                        );
                        return;
                      }
                      final units =
                          ref.read(displayUnitsProvider).asData?.value ??
                          const DisplayUnits();
                      scale = FishReference(
                        text,
                        value * (units.length == 'ft' ? 0.3048 : 1),
                      );
                    }
                    if (!await consent() || !current) return;
                    await action(() async {
                      final id = await repo.start(
                        mediaId!,
                        l.localeName.split('_').first,
                        reference: scale,
                      );
                      if (current) setState(() => requestId = id);
                    });
                  },
            child: Text(l.fishRecognitionTitle),
          ),
          if (saved != null) ...[
            if (saved.phase == 'uncertain') Text(l.recognitionUncertain),
            if (saved.errorCode == 'recognition_source_unavailable')
              InformationNotice(text: l.recognitionSourceUnavailable),
            if (saved.errorCode == 'quota_exhausted') Text(l.recQuotaExhausted),
            Text(
              saved.answer != null
                  ? l.recognitionSaved
                  : saved.phase == 'failed'
                  ? l.fishRecognitionUnavailable
                  : l.recognitionPending,
            ),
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
            if (saved.answer != null)
              FishRecognitionReview(key: ValueKey(saved.id), saved: saved),
          ],
          for (final record in records)
            ListTile(
              title: Text(
                record.answer != null
                    ? l.recognitionSaved
                    : record.phase == 'failed'
                    ? l.fishRecognitionUnavailable
                    : l.recognitionPending,
              ),
              subtitle: record.answer == null
                  ? null
                  : Text(
                      DateFormat.yMd(l.localeName).add_jm().format(
                        DateTime.parse(record.result!['checked_at']! as String)
                            .toLocal(),
                      ),
                    ),
              onTap: () => setState(() {
                requestId = record.id;
                mediaId = record.mediaId;
              }),
            ),
        ],
      ),
    );
  }
}

class FishRecognitionReview extends ConsumerStatefulWidget {
  const new({required this.saved, super.key});
  final SavedFishRecognition saved;
  @override
  ConsumerState<FishRecognitionReview> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<FishRecognitionReview> {
  final length = TextEditingController();
  final weight = TextEditingController();
  String? scientific;
  String? speciesId;
  String? catalogueVersion;
  bool confirmed = false;
  bool busy = false;
  bool dirty = false;
  String? baseReviewPayload;
  @override
  void initState() {
    super.initState();
    unawaited(loadReview());
  }

  Future<void> loadReview() async {
    final data = await ref
        .read(fishRecognitionRepositoryProvider)
        .watchReview(widget.saved.owner, widget.saved.id)
        .first;
    if (!current) return;
    baseReviewPayload = data == null ? null : jsonEncode(data);
    if (data == null || dirty) return;
    final units =
        ref.read(displayUnitsProvider).asData?.value ?? const DisplayUnits();
    setState(() {
      scientific = data['scientific_name'] as String?;
      speciesId = data['species_id'] as String?;
      catalogueVersion = data['catalogue_version'] as String?;
      final lengthM = data['actual_length_m'] as num?;
      final weightKg = data['actual_weight_kg'] as num?;
      length.text = lengthM == null
          ? ''
          : (lengthM / (units.length == 'ft' ? 0.3048 : 1)).toString();
      weight.text = weightKg == null
          ? ''
          : (weightKg / (units.weight == 'lb' ? 0.45359237 : 1)).toString();
      confirmed = true;
    });
  }

  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch &&
      ref.read(mediaOwnerContextProvider).cloudAllowed;
  @override
  void dispose() {
    length.dispose();
    weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final saved = widget.saved;
    final answer = saved.answer!;
    final units =
        ref.watch(displayUnitsProvider).asData?.value ?? const DisplayUnits();
    final format = MeasurementFormatter(units: units, l10n: l);
    final raw = answer.raw;
    final assets =
        ref.watch(mediaAssetsProvider(saved.owner)).asData?.value ?? [];
    final asset = assets.where((a) => a.id == saved.mediaId).firstOrNull;
    final variants = asset?.remote?['variants'];
    final sourceValid =
        asset != null &&
        !asset.remoteDeleted &&
        variants is List<Object?> &&
        variants.any(
          (v) =>
              v is Map<String, Object?> &&
              v['variant'] == 'processed' &&
              v['sha256'] == saved.sourceSha256,
        );
    final resolved = answer.result['resolved_species']! as Map<String, Object?>;
    final resolvedItems = [
      resolved['identification'],
      ...(resolved['alternatives']! as List<Object?>),
    ].whereType<Map<String, Object?>>().toList();
    Map<String, Object?>? resolution(String name) =>
        resolvedItems.where((r) => r['scientific_name'] == name).firstOrNull;
    String title(Map<String, Object?> candidate) {
      final name = candidate['scientific_name']! as String;
      final match = resolution(name);
      final id = match?['species_id'];
      if (id is! String) return name;
      final cached = ref.watch(speciesDetailsProvider(id)).asData?.value;
      if (cached == null ||
          cached.metadata.version != resolved['catalogue_version']) {
        return name;
      }
      final names = cached.taxon.names(l.localeName.split('_').first);
      return names.isEmpty ? name : '${names.join(' / ')}\n$name';
    }

    String score(Object? value) =>
        value == null ? '' : (value as num).toString();
    final candidates = [
      if (raw['identification'] != null) raw['identification'],
      ...(raw['alternatives']! as List<Object?>),
    ].cast<Map<String, Object?>>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.fishRecognitionReviewTitle),
        Text(
          DateFormat.yMd(l.localeName).add_jm().format(
            DateTime.parse(answer.result['checked_at']! as String).toLocal(),
          ),
        ),
        if (raw['status'] == 'unavailable')
          InformationNotice(text: l.fishRecognitionUnavailable),
        for (final recommendation in raw['recommendations']! as List<Object?>)
          if (recommendation is Map<String, Object?>)
            ListTile(
              title: Text(recommendation['title']! as String),
              subtitle: Text(
                '${recommendation['reason']}\n${(recommendation['warnings']! as List).join('\n')}',
              ),
            ),
        if ((answer.result['warnings']! as List).isNotEmpty)
          Text(l.recognitionWarning),

        Text(l.fishRecognitionUnknownLegality),
        if (!sourceValid)
          InformationNotice(text: l.recognitionSourceUnavailable),
        for (final candidate in candidates)
          ListTile(
            selected: scientific == candidate['scientific_name'],
            leading: Icon(
              scientific == candidate['scientific_name']
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            onTap: busy
                ? null
                : () => setState(() {
                    dirty = true;
                    scientific = candidate['scientific_name']! as String;
                    speciesId =
                        resolution(scientific!)?['species_id'] as String?;
                    catalogueVersion = resolved['catalogue_version']! as String;
                    confirmed = false;
                  }),
            title: Text(title(candidate)),
            subtitle: Text(
              [
                if (candidate['confidence'] != null)
                  l.recConfidence(score(candidate['confidence'])),
                (candidate['visible_features']! as List).join(', '),
              ].join('\n'),
            ),
          ),
        OutlinedButton(
          onPressed: busy
              ? null
              : () async {
                  final value = await Navigator.push<SpeciesSelection>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const SpeciesScreen(selectionMode: true),
                    ),
                  );
                  if (current && value != null) {
                    setState(() {
                      dirty = true;
                      scientific = value.scientificName;
                      speciesId = value.speciesId;
                      catalogueVersion = value.catalogVersion;
                      confirmed = false;
                    });
                  }
                },
          child: Text(l.fishRecognitionChooseSpecies),
        ),
        if (scientific != null) Text(scientific!),
        for (final key in ['length', 'weight'])
          Builder(
            builder: (_) {
              final value = raw[key] as Map<String, Object?>?;
              if (value == null) return const SizedBox.shrink();
              return ListTile(
                title: Text(
                  key == 'length'
                      ? l.fishRecognitionEstimatedLength
                      : l.fishRecognitionEstimatedWeight,
                ),
                subtitle: AvailableText(
                  '${key == 'length' ? format.length((value['lower_m']! as num).toDouble()) : format.weight((value['lower_kg']! as num).toDouble())} – ${key == 'length' ? format.length((value['upper_m']! as num).toDouble()) : format.weight((value['upper_kg']! as num).toDouble())}\n${l.recConfidence(score(value['confidence']))}\n${value['reason']}',
                ),
              );
            },
          ),
        InformationNotice(text: l.fishRecognitionActualNotice),
        TextField(
          controller: length,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {
            dirty = true;
            confirmed = false;
          }),
          decoration: InputDecoration(
            labelText: '${l.fishRecognitionActualLength} (${units.length})',
          ),
        ),
        TextField(
          controller: weight,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {
            dirty = true;
            confirmed = false;
          }),
          decoration: InputDecoration(
            labelText: '${l.fishRecognitionActualWeight} (${units.weight})',
          ),
        ),
        FilledButton(
          key: const ValueKey('fish-recognition-confirm'),
          onPressed: busy || !sourceValid || scientific == null
              ? null
              : () async {
                  double? parse(String text) {
                    if (text.trim().isEmpty) return null;
                    final n = double.tryParse(text.replaceAll(',', '.'));
                    if (n == null || !n.isFinite || n < 0) {
                      throw const FormatException('Invalid measurement.');
                    }
                    return n;
                  }

                  setState(() => busy = true);
                  try {
                    final actualLength = parse(length.text);
                    final actualWeight = parse(weight.text);
                    final repo = ref.read(fishRecognitionRepositoryProvider);
                    final latest = await repo.read(saved.owner, saved.id);
                    if (!current ||
                        latest == null ||
                        jsonEncode(latest.toJson()) !=
                            jsonEncode(saved.toJson()) ||
                        !await repo.sourceCurrent(latest)) {
                      throw const FormatException('Review changed.');
                    }
                    if (!current) return;
                    final ok = await repo.confirmReview(
                      latest,
                      {
                        'scientific_name': scientific,
                        'species_id': speciesId,
                        'catalogue_version': catalogueVersion,
                        'actual_length_m': actualLength == null
                            ? null
                            : actualLength *
                                  (units.length == 'ft' ? 0.3048 : 1),
                        'actual_weight_kg': actualWeight == null
                            ? null
                            : actualWeight *
                                  (units.weight == 'lb' ? 0.45359237 : 1),
                        'confirmed_at': DateTime.now()
                            .toUtc()
                            .toIso8601String(),
                      },
                      jsonEncode(latest.toJson()),
                      expectedReviewPayload: baseReviewPayload,
                    );
                    if (!ok) throw const FormatException('Review changed.');
                    final persisted = await repo
                        .watchReview(saved.owner, saved.id)
                        .first;
                    if (current) {
                      setState(() {
                        baseReviewPayload = persisted == null
                            ? null
                            : jsonEncode(persisted);
                        confirmed = true;
                        dirty = false;
                      });
                    }
                  } on Object {
                    if (context.mounted && current) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l.fishRecognitionReviewChanged)),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
          child: Text(l.confirmButton),
        ),
        if (confirmed) Text(l.fishRecognitionConfirmed),
      ],
    );
  }
}
