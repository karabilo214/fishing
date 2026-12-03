import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishingTargetLabel extends ConsumerWidget {
  const new({required this.selection, super.key});
  final SpeciesSelection selection;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(speciesDetailsProvider(selection.speciesId)).value;
    final names = saved?.metadata.version == selection.catalogVersion
        ? saved!.taxon.names(Localizations.localeOf(context).languageCode)
        : const <String>[];
    final label = names.isEmpty
        ? selection.scientificName
        : '${names.join(' / ')}\n${selection.scientificName}';
    return Text(label);
  }
}
