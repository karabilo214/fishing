import 'dart:async';

import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_photo_picker.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

class TackleEditor extends ConsumerStatefulWidget {
  const new({required this.ownerId, this.itemId, super.key});
  final String ownerId;
  final String? itemId;
  @override
  ConsumerState<TackleEditor> createState() => _TackleEditorState();
}

class _TackleEditorState extends ConsumerState<TackleEditor> {
  final controllers = <String, TextEditingController>{};
  final changed = <String>{};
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
      'length_m',
      'weight_kg',
      'quantity',
    ]) {
      final value = existing?.data[key] ?? (key == 'quantity' ? 1 : null);
      final converted = key == 'length_m' && value is num
          ? value / (lengthUnit == 'ft' ? 0.3048 : 1)
          : key == 'weight_kg' && value is num
          ? value / (weightUnit == 'lb' ? 0.45359237 : 1)
          : value;
      controllers[key] = TextEditingController(
        text: converted?.toString() ?? '',
      );
    }
    setState(() => loaded = true);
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
    for (final key in ['length_m', 'weight_kg', 'quantity']) {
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
                (key == 'length_m'
                    ? (lengthUnit == 'ft' ? 0.3048 : 1)
                    : (weightUnit == 'lb' ? 0.45359237 : 1));
    }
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
      saved = await repo.update(
        widget.ownerId,
        widget.itemId!,
        (latest) => !current
            ? null
            : latest.change({
                for (final key in changed) key: values[key],
                'updated_at': values['updated_at'],
              }),
      );
    }
    if (!mounted || !current) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.tackleDeleted)));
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
              for (final value in TackleCategory.values)
                DropdownMenuItem(
                  value: value,
                  child: Text(tackleCategoryLabel(l, value)),
                ),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() {
                    category = value;
                    changed.add('category');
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
                keyboardType:
                    ['length_m', 'weight_kg', 'quantity'].contains(entry.key)
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.text,
                onChanged: (_) => changed.add(entry.key),
              ),
            ),
          SwitchListTile(
            title: Text(l.tackleAvailable),
            value: available,
            onChanged: busy
                ? null
                : (value) => setState(() {
                    available = value;
                    changed.add('available');
                  }),
          ),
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
                        changed.add('photo_ids');
                      });
                    }
                  },
            icon: const Icon(Icons.photo_library),
            label: Text('${l.tacklePhotos}: ${photos.length}'),
          ),
          Text(
            widget.ownerId == guestUserId
                ? l.tackleLocalNotice
                : l.tackleSyncNotice,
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
            TextButton(
              onPressed: busy ? null : () => run(remove),
              child: Text(l.tackleDelete),
            ),
          ],
        ],
      ),
    );
  }
}
