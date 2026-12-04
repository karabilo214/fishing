import 'dart:async';

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/catches/presentation/catch_ai_picker.dart';
import 'package:fishtactix/features/catches/presentation/catch_tackle_picker.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_target_label.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/species/presentation/species_screen.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_photo_picker.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

class CatchDetailEditor extends ConsumerStatefulWidget {
  const new({
    required this.owner,
    required this.sessionId,
    this.eventId,
    this.captureOnOpen = false,
    super.key,
  });
  final String owner;
  final String sessionId;
  final String? eventId;
  final bool captureOnOpen;

  @override
  ConsumerState<CatchDetailEditor> createState() => _CatchDetailEditorState();
}

class _IndividualFields {
  new({CatchIndividualActual? value})
    : id = value?.id ?? const Uuid().v4(),
      length = TextEditingController(),
      weight = TextEditingController(),
      lengthType = value?.lengthType;
  final String id;
  final TextEditingController length;
  final TextEditingController weight;
  String? lengthType;
  void dispose() {
    length.dispose();
    weight.dispose();
  }
}

class _CatchDetailEditorState extends ConsumerState<CatchDetailEditor> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  late final String eventId = widget.eventId ?? const Uuid().v4();
  final quantity = TextEditingController();
  final retained = TextEditingController();
  final released = TextEditingController();
  final unknown = TextEditingController();
  final groupWeight = TextEditingController();
  final notes = TextEditingController();
  final individuals = <_IndividualFields>[];
  CatchSpecies? species;
  DateTime? caughtAt;
  List<String> photos = [];
  List<String> tackle = [];
  int? baseVersion;
  FishingCatchDetails? saved;
  CatchRecognitionSelection? recognition;
  bool outcomesKnown = false;
  bool loading = true;
  bool busy = false;
  late DisplayUnits units;

  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == widget.owner &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;
  double get lengthFactor => units.length == 'ft' ? 0.3048 : 1;
  double get weightFactor => units.weight == 'lb' ? 0.45359237 : 1;

  @override
  void initState() {
    super.initState();
    units =
        ref.read(displayUnitsProvider).asData?.value ?? const DisplayUnits();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final value = await ref
          .read(catchRepositoryProvider)
          .read(widget.owner, eventId);
      if (!mounted || !current) return;
      if (value != null) {
        saved = value;
        baseVersion = value.version;
        final input = value.input;
        species = input.species;
        quantity.text = input.quantity?.toString() ?? '';
        outcomesKnown = input.outcomes != null;
        retained.text = input.outcomes?.retained.toString() ?? '';
        released.text = input.outcomes?.released.toString() ?? '';
        unknown.text = input.outcomes?.unknown.toString() ?? '';
        groupWeight.text = input.groupTotalWeightKg == null
            ? ''
            : (input.groupTotalWeightKg! / weightFactor).toString();
        caughtAt = input.caughtAt;
        photos = List.of(input.photoIds);
        tackle = List.of(input.tackleIds);
        notes.text = input.notes ?? '';
        for (final actual in input.individuals) {
          final fields = _IndividualFields(value: actual);
          fields.length.text = actual.actualLengthM == null
              ? ''
              : (actual.actualLengthM! / lengthFactor).toString();
          fields.weight.text = actual.actualWeightKg == null
              ? ''
              : (actual.actualWeightKg! / weightFactor).toString();
          individuals.add(fields);
        }
      }
      setState(() => loading = false);
      if (widget.captureOnOpen) await capture();
    } on Object {
      if (mounted && current) {
        setState(() => loading = false);
        notice(AppLocalizations.of(context).fishingSaveFailed);
      }
    }
  }

  void notice(String message) {
    if (!mounted || !current) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    for (final controller in [
      quantity,
      retained,
      released,
      unknown,
      groupWeight,
      notes,
    ]) {
      controller.dispose();
    }
    for (final fields in individuals) {
      fields.dispose();
    }
    super.dispose();
  }

  int? integer(String value) {
    if (value.trim().isEmpty) return null;
    final parsed = int.tryParse(value.trim());
    if (parsed == null || parsed < 0) throw const FormatException();
    return parsed;
  }

  double? positive(String value) {
    if (value.trim().isEmpty) return null;
    final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      throw const FormatException();
    }
    return parsed;
  }

  CatchDetailsInput input() => CatchDetailsInput(
    species: species,
    quantity: integer(quantity.text),
    outcomes: outcomesKnown
        ? CatchOutcomes(
            retained: integer(retained.text) ?? (throw const FormatException()),
            released: integer(released.text) ?? (throw const FormatException()),
            unknown: integer(unknown.text) ?? (throw const FormatException()),
          )
        : null,
    groupTotalWeightKg: positive(groupWeight.text) == null
        ? null
        : positive(groupWeight.text)! * weightFactor,
    individuals: [
      for (final fields in individuals)
        CatchIndividualActual(
          id: fields.id,
          actualLengthM: positive(fields.length.text) == null
              ? null
              : positive(fields.length.text)! * lengthFactor,
          actualWeightKg: positive(fields.weight.text) == null
              ? null
              : positive(fields.weight.text)! * weightFactor,
          lengthType: fields.lengthType,
        ),
    ],
    caughtAt: caughtAt,
    photoIds: photos,
    tackleIds: tackle,
    notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
  );

  Future<void> save() async {
    if (!current || busy || loading) return;
    final l = AppLocalizations.of(context);
    try {
      final draft = input();
      setState(() => busy = true);
      final result = await ref
          .read(catchRepositoryProvider)
          .save(
            widget.owner,
            widget.sessionId,
            eventId,
            input: draft,
            baseVersion: baseVersion,
            createEvent: widget.eventId == null,
            applyRecognition: recognition?.ref,
          );
      if (!mounted || !current) return;
      switch (result.status) {
        case CatchSaveStatus.saved:
          Navigator.pop(context, true);
        case CatchSaveStatus.conflict:
          notice(l.fishingCatchConflict);
        case CatchSaveStatus.referencesUnavailable:
          notice(l.fishingCatchReferencesUnavailable);
        case CatchSaveStatus.unavailable:
        case CatchSaveStatus.eventDeleted:
          notice(l.fishingSaveFailed);
      }
    } on FormatException {
      notice(l.fishingCatchInvalid);
    } on Object {
      notice(l.fishingSaveFailed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void clearNotice() {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..removeCurrentSnackBar();
  }

  Future<void> chooseSpecies() async {
    clearNotice();
    final value = await Navigator.push<SpeciesSelection>(
      context,
      MaterialPageRoute(
        builder: (_) => const SpeciesScreen(selectionMode: true),
      ),
    );
    if (mounted && current && value != null) {
      setState(
        () => species = CatchSpecies(
          scientificName: value.scientificName,
          speciesId: value.speciesId,
          catalogueVersion: value.catalogVersion,
        ),
      );
    }
  }

  Future<void> choosePhotos({List<String>? candidate}) async {
    clearNotice();
    final result = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => TacklePhotoPicker(
          selected: candidate ?? photos,
          purpose: MediaPurpose.fish,
        ),
      ),
    );
    if (mounted && current && result != null) setState(() => photos = result);
  }

  Future<void> capture() async {
    if (!current || busy) return;
    final l = AppLocalizations.of(context);
    clearNotice();
    setState(() => busy = true);
    try {
      final id = await ref
          .read(mediaRepositoryProvider)
          .pickForAttachment(MediaPurpose.fish, ImageSource.camera);
      if (!mounted || !current) return;
      if (id != null) await choosePhotos(candidate: {...photos, id}.toList());
    } on Object {
      notice(l.mediaLocalDataError);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseTackle() async {
    clearNotice();
    final result = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => CatchTacklePicker(selected: tackle)),
    );
    if (mounted && current && result != null) setState(() => tackle = result);
  }

  Future<void> chooseRecognition() async {
    clearNotice();
    final value = await Navigator.push<CatchRecognitionSelection>(
      context,
      MaterialPageRoute(builder: (_) => CatchAiPicker(owner: widget.owner)),
    );
    if (mounted && current && value != null) {
      setState(() => recognition = value);
    }
  }

  Future<void> chooseTime() async {
    clearNotice();
    final initial = caughtAt?.toLocal() ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1),
      lastDate: DateTime.now(),
    );
    if (!mounted || !current || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || !current || time == null) return;
    setState(
      () => caughtAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ).toUtc(),
    );
  }

  Future<void> delete() async {
    if (!current || busy || widget.eventId == null) return;
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.fishingCatchDelete),
        content: Text(l.fishingCatchDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.tackleCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.fishingCatchDelete),
          ),
        ],
      ),
    );
    if (!mounted || !current || confirmed != true) return;
    setState(() => busy = true);
    try {
      final result = await ref
          .read(catchRepositoryProvider)
          .delete(
            widget.owner,
            widget.sessionId,
            eventId,
            baseVersion: baseVersion,
          );
      if (!mounted || !current) return;
      if (result.status == CatchSaveStatus.saved) {
        Navigator.pop(context, true);
      } else {
        notice(
          result.status == CatchSaveStatus.conflict
              ? l.fishingCatchConflict
              : l.fishingSaveFailed,
        );
      }
    } on Object {
      notice(l.fishingSaveFailed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget number(TextEditingController controller, String label, String key) =>
      TextField(
        key: ValueKey(key),
        controller: controller,
        enabled: !busy,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) {
    ref.watch(mediaOwnerContextProvider);
    final l = AppLocalizations.of(context);
    if (!mounted || !current) {
      return Scaffold(body: Center(child: AvailableText(l.noData)));
    }
    final equipment = ref.watch(tackleItemsProvider(widget.owner)).value;
    final selection =
        species?.speciesId == null || species?.catalogueVersion == null
        ? null
        : SpeciesSelection(
            speciesId: species!.speciesId!,
            scientificName: species!.scientificName,
            catalogVersion: species!.catalogueVersion!,
          );
    return Scaffold(
      appBar: AppBar(title: Text(l.fishingCatchTitle)),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(l.fishingLocalOnly),
                Text(l.fishingCatchSpecies),
                if (selection != null)
                  FishingTargetLabel(selection: selection)
                else
                  Text(species?.scientificName ?? l.fishingCatchUnknown),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: busy ? null : chooseSpecies,
                      child: Text(l.fishingCatchSpecies),
                    ),
                    if (species != null)
                      IconButton(
                        tooltip: l.fishingCatchUnknown,
                        onPressed: busy
                            ? null
                            : () => setState(() => species = null),
                        icon: const Icon(Icons.clear),
                      ),
                  ],
                ),
                number(quantity, l.fishingCatchQuantity, 'catch-quantity'),
                SwitchListTile(
                  value: outcomesKnown,
                  onChanged: busy
                      ? null
                      : (value) => setState(() => outcomesKnown = value),
                  title: Text(l.fishingCatchOutcomes),
                ),
                if (outcomesKnown) ...[
                  number(retained, l.fishingCatchRetained, 'catch-retained'),
                  number(released, l.fishingCatchReleased, 'catch-released'),
                  number(
                    unknown,
                    l.fishingCatchUnknownOutcome,
                    'catch-unknown',
                  ),
                ],
                number(
                  groupWeight,
                  '${l.fishingCatchGroupWeight} (${units.weight})',
                  'catch-group-weight',
                ),
                Text(
                  l.fishingCatchActual,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final fields in individuals)
                  Card(
                    key: ValueKey(fields.id),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Text(l.fishingCatchIndividual),
                          number(
                            fields.length,
                            '${l.fishingCatchLength} (${units.length})',
                            'catch-length-${fields.id}',
                          ),
                          number(
                            fields.weight,
                            '${l.fishingCatchWeight} (${units.weight})',
                            'catch-weight-${fields.id}',
                          ),
                          DropdownButtonFormField<String>(
                            initialValue: fields.lengthType,
                            decoration: InputDecoration(
                              labelText: l.fishingCatchLengthType,
                            ),
                            items: [
                              DropdownMenuItem<String>(
                                child: Text(l.fishingCatchUnknown),
                              ),
                              for (final type in ['TL', 'FL', 'SL'])
                                DropdownMenuItem(
                                  value: type,
                                  child: Text(type),
                                ),
                            ],
                            onChanged: busy
                                ? null
                                : (value) =>
                                      setState(() => fields.lengthType = value),
                          ),
                          IconButton(
                            tooltip: l.fishingCatchDelete,
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    individuals.remove(fields);
                                    fields.dispose();
                                  }),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                        ],
                      ),
                    ),
                  ),
                TextButton.icon(
                  key: const ValueKey('catch-add-individual'),
                  onPressed: busy
                      ? null
                      : () => setState(
                          () => individuals.add(_IndividualFields()),
                        ),
                  icon: const Icon(Icons.add),
                  label: Text(l.fishingCatchAddIndividual),
                ),
                Text(l.fishingCatchCaughtAt),
                Text(
                  caughtAt == null
                      ? l.fishingCatchUnknown
                      : DateFormat.yMd(l.localeName)
                            .add_Hm()
                            .format(caughtAt!.toLocal()),
                ),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: busy ? null : chooseTime,
                      child: Text(l.fishingCatchCaughtAt),
                    ),
                    if (caughtAt != null)
                      IconButton(
                        tooltip: l.fishingCatchUnknown,
                        onPressed: busy
                            ? null
                            : () => setState(() => caughtAt = null),
                        icon: const Icon(Icons.clear),
                      ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Text(l.fishingCatchTimeNotice),
                    OutlinedButton(
                      onPressed: busy ? null : choosePhotos,
                      child: Text('${l.fishingCatchPhotos}: ${photos.length}'),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : chooseTackle,
                      child: Text(l.fishingCatchTackle),
                    ),
                    for (final id in tackle)
                      AvailableText(
                        equipment
                                ?.where((item) => item.id == id)
                                .firstOrNull
                                ?.name ??
                            l.noData,
                      ),
                    Text(
                      l.fishingCatchAi,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : chooseRecognition,
                      child: Text(l.fishingCatchChooseAi),
                    ),
                    if (recognition?.snapshot ?? saved?.aiSnapshot
                        case final CatchAiSnapshot snapshot)
                      CatchAiEstimates(snapshot: snapshot),
                    TextField(
                      key: const ValueKey('catch-notes'),
                      controller: notes,
                      enabled: !busy,
                      maxLength: 10000,
                      maxLines: null,
                      decoration: InputDecoration(
                        labelText: l.fishingCatchNotes,
                      ),
                    ),
                    FilledButton(
                      key: const ValueKey('catch-save'),
                      onPressed: busy ? null : save,
                      child: Text(l.fishingCatchSave),
                    ),
                    if (widget.eventId != null)
                      TextButton(
                        key: const ValueKey('catch-delete'),
                        onPressed: busy ? null : delete,
                        child: Text(l.fishingCatchDelete),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
