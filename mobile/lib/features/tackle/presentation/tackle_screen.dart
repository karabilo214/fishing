// Localized declarative widgets retain readable formatter layout.
// ignore_for_file: lines_longer_than_80_chars
// Long localized summaries retain formatter layout.

import 'dart:async';

import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/tackle/data/tackle_category_repository.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_editor.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_info_notice.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_labels.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_recognition_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class TackleScreen extends ConsumerStatefulWidget {
  const new({super.key});
  @override
  ConsumerState<TackleScreen> createState() => _TackleScreenState();
}

class _TackleScreenState extends ConsumerState<TackleScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(
      Future<void>.microtask(() async {
        if (mounted) await ref.read(tackleCategoryRepositoryProvider).refresh();
      }),
    );
  }

  bool archived = false;
  String query = '';
  void open(String owner, [String? id]) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => TackleEditor(ownerId: owner, itemId: id),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final owner = ref.watch(tackleOwnerProvider);
    final units = ref.watch(displayUnitsProvider).asData?.value;
    final formatter = units == null
        ? null
        : MeasurementFormatter(units: units, l10n: l);
    final intents = owner == null
        ? null
        : ref.watch(tackleMediaIntentsProvider(owner)).asData?.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.tackleTitle),
        actions: [
          if (owner != null)
            IconButton(
              tooltip: l.tackleAdd,
              onPressed: () => open(owner),
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: owner == null
          ? Center(child: AvailableText(l.noData))
          : ref
                .watch(tackleItemsProvider(owner))
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(child: Text(l.tackleSaveError)),
                  data: (items) {
                    final shown = items
                        .where(
                          (item) =>
                              (archived || !item.archived) &&
                              item.name.toLowerCase().contains(
                                query.toLowerCase(),
                              ),
                        )
                        .toList();
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const TackleRecognitionScreen(),
                            ),
                          ),
                          icon: const Icon(Icons.image_search),
                          label: Text(l.tackleRecognize),
                        ),
                        TextField(
                          decoration: InputDecoration(
                            labelText: l.tackleName,
                            prefixIcon: const Icon(Icons.search),
                          ),
                          onChanged: (value) => setState(() => query = value),
                        ),
                        SwitchListTile(
                          title: Text(l.tackleShowArchived),
                          value: archived,
                          onChanged: (value) =>
                              setState(() => archived = value),
                        ),
                        if (shown.isEmpty) TackleInfoNotice(l.tackleEmpty),
                        for (final item in shown)
                          Card(
                            child: ListTile(
                              title: Text(item.name),
                              subtitle: AvailableText(
                                '${tackleCategoryLabel(l, item.category, ref.watch(tackleCategoryCatalogProvider).asData?.value)} · ${l.tackleQuantity}: ${item.quantity}'
                                '\n${item.archived
                                    ? l.tackleArchived
                                    : item.available
                                    ? l.tackleAvailable
                                    : l.tackleUnavailable}'
                                '${formatter != null && item.data['length_m'] != null ? '\n${l.tackleLength}: ${formatter.length((item.data['length_m']! as num).toDouble(), fractionDigits: 3)}' : ''}'
                                '${formatter != null && item.data['weight_kg'] != null ? '\n${l.tackleWeight}: ${formatter.weight((item.data['weight_kg']! as num).toDouble(), fractionDigits: 3)}' : ''}'
                                '${intents?.any((intent) => intent.tackleId == item.id && intent.action == 'upload') == true ? '\n${l.tacklePendingPhotos}' : ''}',
                              ),
                              isThreeLine: true,
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => open(owner, item.id),
                            ),
                          ),
                      ],
                    );
                  },
                ),
    );
  }
}
