import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Selects existing owner-private equipment without changing its availability.
class CatchTacklePicker extends ConsumerStatefulWidget {
  const new({required this.selected, super.key});
  final List<String> selected;

  @override
  ConsumerState<CatchTacklePicker> createState() => _CatchTacklePickerState();
}

class _CatchTacklePickerState extends ConsumerState<CatchTacklePicker> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  late final Set<String> selected = widget.selected.toSet();

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(mediaOwnerContextProvider);
    final l = AppLocalizations.of(context);
    final owner = current.ownerId;
    if (owner == null ||
        owner != access.ownerId ||
        current.sessionEpoch != access.sessionEpoch) {
      return Scaffold(body: Center(child: AvailableText(l.noData)));
    }
    final saved = ref.watch(tackleItemsProvider(owner));
    return Scaffold(
      appBar: AppBar(title: Text(l.tackleTitle)),
      body: saved.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(child: Text(l.fishingSaveFailed)),
        data: (items) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (items.isEmpty) Text(l.tackleEmpty),
            for (final item in items)
              CheckboxListTile(
                value: selected.contains(item.id),
                title: Text(item.name),
                subtitle: item.archived ? Text(l.tackleArchived) : null,
                onChanged: (checked) => setState(() {
                  if (checked == true) {
                    selected.add(item.id);
                  } else {
                    selected.remove(item.id);
                  }
                }),
              ),
            for (final id in selected.where(
              (id) => !items.any((item) => item.id == id),
            ))
              CheckboxListTile(
                value: true,
                title: AvailableText(l.noData),
                onChanged: (_) => setState(() => selected.remove(id)),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected.toList()),
              child: Text(l.confirmButton),
            ),
          ],
        ),
      ),
    );
  }
}
