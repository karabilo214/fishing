import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/units/depth_range.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/tackle/data/tackle_category_repository.dart';
import 'package:fishtactix/features/tackle/data/tackle_recognition_repository.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:fishtactix/features/tackle/domain/tackle_recognition.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_labels.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_photo_picker.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_recognition_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

class TackleEditor extends ConsumerStatefulWidget {
  const new({
    required this.ownerId,
    this.itemId,
    this.recognitionSelection,
    super.key,
  });
  final TackleRecognitionSelection? recognitionSelection;
  final String ownerId;
  final String? itemId;
  @override
  ConsumerState<TackleEditor> createState() => _TackleEditorState();
}

class _TackleEditorState extends ConsumerState<TackleEditor> {
  static const _depthControls = ['working-depth-min', 'working-depth-max'];
  static const List<String> _measurementControls = [
    'length_m',
    'weight_kg',
    ..._depthControls,
  ];
  final controllers = <String, TextEditingController>{};
  final changed = <String>{};
  final _revisions = <String, int>{};
  final _proposalExpected = <String, Object?>{};
  void edited(String key) {
    changed.add(key);
    _revisions[key] = (_revisions[key] ?? 0) + 1;
    _proposalExpected.remove(key);
  }

  TackleCategory? category;
  bool available = true;
  bool busy = false;
  bool loaded = false;
  List<String> photos = [];
  String lengthUnit = 'm';
  String weightUnit = 'kg';
  late final int epoch = ref.read(mediaOwnerContextProvider).sessionEpoch;
  TackleItem? initial;
  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == widget.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == epoch;
  Future<void> load() async {
    if (loaded) return;
    final existing = widget.itemId == null
        ? null
        : await ref
              .read(tackleRepositoryProvider)
              .watch(widget.ownerId, widget.itemId!)
              .first;
    if (!current) return;
    initial = existing;
    final units = ref.read(displayUnitsProvider).asData?.value;
    lengthUnit = units?.length ?? 'm';
    weightUnit = units?.weight ?? 'kg';
    category = existing?.category;
    available = existing?.available ?? true;
    photos = existing?.photoIds ?? [];
    for (final key in [
      'name',
      ...TackleItem.optionalText,
      ..._measurementControls,
      'quantity',
    ]) {
      final value = switch (key) {
        'working-depth-min' => existing?.workingDepth?.minM,
        'working-depth-max' => existing?.workingDepth?.maxM,
        _ => existing?.data[key] ?? (key == 'quantity' ? 1 : null),
      };
      final converted =
          (key == 'length_m' || _depthControls.contains(key)) && value is num
          ? value / (lengthUnit == 'ft' ? 0.3048 : 1)
          : key == 'weight_kg' && value is num
          ? value / (weightUnit == 'lb' ? 0.45359237 : 1)
          : value;
      controllers[key] = TextEditingController(
        text: converted?.toString() ?? '',
      );
    }
    setState(() => loaded = true);
    if (widget.recognitionSelection
        case final TackleRecognitionSelection selection) {
      await applyProposal(selection, const {});
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(Future<void>.microtask(load));
  }

  Future<void> run(Future<void> Function() body) async {
    setState(() => busy = true);
    try {
      await body();
    } on Object {
      if (mounted && current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).tackleSaveError)),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (!current) return;
    final l = AppLocalizations.of(context);
    final values = <String, Object?>{};
    var valid = category != null && controllers['name']!.text.trim().isNotEmpty;
    for (final key in [..._measurementControls, 'quantity']) {
      final text = controllers[key]!.text.trim().replaceAll(',', '.');
      final number = text.isEmpty && key != 'quantity'
          ? null
          : num.tryParse(text);
      if (text.isNotEmpty &&
              (number == null || !number.isFinite || number < 0) ||
          key == 'quantity' &&
              (number == null || number != number.roundToDouble())) {
        valid = false;
      }
      values[key] = key == 'quantity'
          ? number?.toInt()
          : number == null
          ? null
          : number *
                ((key == 'length_m' || _depthControls.contains(key))
                    ? (lengthUnit == 'ft' ? 0.3048 : 1)
                    : (weightUnit == 'lb' ? 0.45359237 : 1));
    }
    final depth = {
      'min': values.remove(_depthControls[0]),
      'max': values.remove(_depthControls[1]),
    };
    final range = readDepthRange(depth);
    if (range == null && depth.values.any((value) => value != null)) {
      valid = false;
    }
    values['working_depth_m'] = range == null ? null : depthRangeJson(range);
    if (!valid) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.tackleInvalid)));
      return;
    }
    for (final key in ['name', ...TackleItem.optionalText]) {
      final text = controllers[key]!.text.trim();
      values[key] = text.isEmpty ? null : text;
    }
    values.addAll({
      'category': category!.name,
      'available': available,
      'photo_ids': photos,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    final repo = ref.read(tackleRepositoryProvider);
    final conflicts = <String>{};
    final bool saved;
    if (widget.itemId == null) {
      saved = await repo.create(
        TackleItem(
          id: const Uuid().v4(),
          ownerId: widget.ownerId,
          data: {
            ...values,
            'archived': false,
            'created_at': values['updated_at'],
          },
        ),
      );
    } else {
      saved = await repo.update(widget.ownerId, widget.itemId!, (latest) {
        if (!current) return null;
        for (final entry in _proposalExpected.entries) {
          if (jsonEncode(latest.data[entry.key]) != jsonEncode(entry.value)) {
            conflicts.add(entry.key);
          }
        }
        if (conflicts.isNotEmpty) return null;
        return latest.change({
          for (final key in changed) key: values[key],
          'updated_at': values['updated_at'],
        });
      });
    }
    if (!mounted || !current) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            conflicts.isEmpty ? l.tackleDeleted : l.recognitionConflict,
          ),
        ),
      );
    }
  }

  Future<void> applyProposal(
    TackleRecognitionSelection selection,
    Map<String, int> revisions,
  ) async {
    if (!current) return;
    final repo = ref.read(tackleRecognitionRepositoryProvider);
    final saved = await repo.read(widget.ownerId, selection.requestId);
    if (saved == null ||
        saved.phase != 'succeeded' ||
        !await repo.sourceCurrent(saved) ||
        !current) {
      if (mounted && current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).recognitionSourceUnavailable,
            ),
          ),
        );
      }
      return;
    }
    final proposed = saved.answer?.proposed;
    if (proposed == null) return;
    final latest = widget.itemId == null
        ? null
        : await ref
              .read(tackleRepositoryProvider)
              .watch(widget.ownerId, widget.itemId!)
              .first;
    if (!mounted || !current) return;
    if (widget.itemId != null && latest == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).tackleDeleted)),
      );
      return;
    }
    final shouldAttach =
        selection.attachPhoto && !photos.contains(saved.mediaId);
    if (shouldAttach) {
      final source = await ref
          .read(mediaRepositoryProvider)
          .read(widget.ownerId, saved.mediaId);
      if (!mounted || !current) return;
      if (source == null || source.remoteDeleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).recognitionSourceUnavailable,
            ),
          ),
        );
        return;
      }
    }
    if (!await repo.sourceCurrent(saved) || !mounted || !current) {
      if (mounted && current) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).recognitionSourceUnavailable,
            ),
          ),
        );
      }
      return;
    }
    final conflicts = <String>{};
    for (final field in selection.fields.where(
      TackleRecognitionAnswer.fields.contains,
    )) {
      final value = proposed[field];
      if (value == null) continue;
      if ((_revisions[field] ?? 0) != (revisions[field] ?? 0) ||
          latest != null &&
              jsonEncode(latest.data[field]) !=
                  jsonEncode(initial?.data[field])) {
        conflicts.add(field);
        continue;
      }
      if (field == 'category') {
        category = TackleCategory.values.byName(value as String);
      } else {
        final display = field == 'length_m'
            ? (value as num) / (lengthUnit == 'ft' ? 0.3048 : 1)
            : field == 'weight_kg'
            ? (value as num) / (weightUnit == 'lb' ? 0.45359237 : 1)
            : value;
        controllers[field]!.text = display.toString();
      }
      changed.add(field);
      _revisions[field] = (_revisions[field] ?? 0) + 1;
      if (latest != null) _proposalExpected[field] = latest.data[field];
    }
    if (shouldAttach) {
      if ((_revisions['photo_ids'] ?? 0) != (revisions['photo_ids'] ?? 0) ||
          latest != null &&
              jsonEncode(latest.photoIds) != jsonEncode(initial?.photoIds)) {
        conflicts.add('photo_ids');
      } else {
        photos = [...photos, saved.mediaId];
        changed.add('photo_ids');
        if (latest != null) _proposalExpected['photo_ids'] = latest.photoIds;
      }
    }
    if (!mounted || !current) return;
    setState(() {});
    if (conflicts.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).recognitionConflict),
        ),
      );
    }
  }

  Future<void> remove() async {
    final l = AppLocalizations.of(context);
    var deletePhotos = false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(l.tackleDelete),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.tackleDeleteNotice),
              Text(l.tackleSharedPhotoNotice),
              if (photos.isNotEmpty)
                CheckboxListTile(
                  value: deletePhotos,
                  title: Text(l.tackleDeletePhotos),
                  onChanged: (value) =>
                      setDialog(() => deletePhotos = value ?? false),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.tackleCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.tackleDelete),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !current) return;
    await ref
        .read(tackleRepositoryProvider)
        .delete(widget.ownerId, widget.itemId!, deletePhotos: deletePhotos);
    if (mounted && current) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.watch(mediaOwnerContextProvider);
    if (!loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!current || widget.itemId != null && initial == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(l.tackleDeleted)),
      );
    }
    final labels = {
      'name': l.tackleName,
      'type': l.tackleType,
      'color': l.tackleColor,
      'size': l.tackleSize,
      'material': l.tackleMaterial,
      'manufacturer': l.tackleManufacturer,
      'model': l.tackleModel,
      'notes': l.tackleNotes,
      'length_m': '${l.tackleLength} ($lengthUnit)',
      'weight_kg': '${l.tackleWeight} ($weightUnit)',
      _depthControls[0]: '${l.tackleWorkingDepthMin} ($lengthUnit)',
      _depthControls[1]: '${l.tackleWorkingDepthMax} ($lengthUnit)',
      'quantity': l.tackleQuantity,
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.itemId == null ? l.tackleAdd : l.tackleEdit),
      ),
      body: ListView(
        key: const ValueKey('tackle-form-list'),
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<TackleCategory>(
            key: const ValueKey('tackle-category'),
            initialValue: category,
            decoration: InputDecoration(labelText: l.tackleCategory),
            items: [
              for (final value
                  in ref
                          .watch(tackleCategoryCatalogProvider)
                          .asData
                          ?.value
                          ?.ordered ??
                      TackleCategory.values)
                DropdownMenuItem(
                  value: value,
                  child: Text(
                    tackleCategoryLabel(
                      l,
                      value,
                      ref.watch(tackleCategoryCatalogProvider).asData?.value,
                    ),
                  ),
                ),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() {
                    category = value;
                    edited('category');
                  }),
          ),
          for (final entry in labels.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: TextField(
                key: ValueKey('tackle-${entry.key}'),
                controller: controllers[entry.key],
                enabled: !busy,
                decoration: InputDecoration(labelText: entry.value),
                maxLines: entry.key == 'notes' ? 3 : 1,
                hintLocales:
                    [..._measurementControls, 'quantity'].contains(entry.key)
                    ? null
                    : [
                        Localizations.localeOf(context),
                        ...AppLocalizations.supportedLocales.where(
                          (locale) => locale != Localizations.localeOf(context),
                        ),
                      ],
                keyboardType:
                    [..._measurementControls, 'quantity'].contains(entry.key)
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.text,
                onChanged: (_) => edited(
                  _depthControls.contains(entry.key)
                      ? 'working_depth_m'
                      : entry.key,
                ),
              ),
            ),
          SwitchListTile(
            title: Text(l.tackleAvailable),
            value: available,
            onChanged: busy
                ? null
                : (value) => setState(() {
                    available = value;
                    edited('available');
                  }),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: busy
                ? null
                : () async {
                    final revisions = Map<String, int>.of(_revisions);
                    final result =
                        await Navigator.push<TackleRecognitionSelection>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TackleRecognitionScreen(
                              returnSelection: true,
                              attachedPhotoIds: photos.toSet(),
                            ),
                          ),
                        );
                    if (result != null && current) {
                      await run(() => applyProposal(result, revisions));
                    }
                  },
            icon: const Icon(Icons.image_search),
            label: Text(l.tackleRecognize),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: busy
                ? null
                : () async {
                    final selected = await Navigator.push<List<String>>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TacklePhotoPicker(selected: photos),
                      ),
                    );
                    if (selected != null && current) {
                      setState(() {
                        photos = selected;
                        edited('photo_ids');
                      });
                    }
                  },
            icon: const Icon(Icons.photo_library),
            label: Text('${l.tacklePhotos}: ${photos.length}'),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: ExplanationButton(
              key: const ValueKey('tackle-storage-info'),
              title: l.tackleSave,
              message: widget.ownerId == guestUserId
                  ? l.tackleLocalNotice
                  : l.tackleSyncNotice,
            ),
          ),
          FilledButton(
            onPressed: busy ? null : () => run(save),
            child: Text(l.tackleSave),
          ),
          if (initial != null) ...[
            TextButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      await ref
                          .read(tackleRepositoryProvider)
                          .update(
                            widget.ownerId,
                            widget.itemId!,
                            (latest) => !current
                                ? null
                                : latest.change({
                                    'archived': !initial!.archived,
                                    'updated_at': DateTime.now()
                                        .toUtc()
                                        .toIso8601String(),
                                  }),
                          );
                      if (context.mounted && current) Navigator.pop(context);
                    }),
              child: Text(
                initial!.archived ? l.tackleRestore : l.tackleArchive,
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: busy ? null : () => run(remove),
              child: Text(l.tackleDelete),
            ),
          ],
        ],
      ),
    );
  }
}
