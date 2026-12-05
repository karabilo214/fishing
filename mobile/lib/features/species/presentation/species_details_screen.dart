// Localized declarative widgets retain readable formatter layout.
// ignore_for_file: lines_longer_than_80_chars
// Localized source facts retain formatter indentation in nested widgets.

import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/species/presentation/species_portrait.dart';
import 'package:fishtactix/features/species/presentation/species_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class SpeciesDetailsScreen extends ConsumerWidget {
  const new({required this.speciesId, super.key});
  final String speciesId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.speciesTitle)),
      body: ref
          .watch(speciesDetailsProvider(speciesId))
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(child: Text(l.speciesDownloadFailed)),
            data: (entry) {
              if (entry == null) {
                return Center(
                  child: InformationNotice(text: l.speciesUnavailable),
                );
              }
              final taxon = entry.taxon;
              final language = l.localeName.split(RegExp('[-_]')).first;
              final editorialNames = taxon.editorialNames(language);
              final classification = speciesObject(
                taxon.data['classification'],
              );
              final labels = [
                l.speciesKingdom,
                l.speciesPhylum,
                l.speciesClass,
                l.speciesOrder,
                l.speciesFamily,
                l.speciesGenus,
              ];
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  SpeciesPortrait(
                    scientificName: taxon.scientificName,
                    iconSize: 38,
                    width: 248,
                    height: 132,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    speciesLocalLabel(taxon, l.localeName),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  SelectableText(
                    '${l.speciesScientificName}: ${taxon.scientificName}',
                  ),
                  if (taxon.data['editorial'] != null &&
                      speciesObject(taxon.data['editorial'])['provenance'] !=
                          null) ...[
                    if (editorialNames != null &&
                        editorialNames.isNotEmpty) ...[
                      Text(
                        l.speciesEditorialNames,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(editorialNames.join(' / ')),
                    ],
                    if (taxon.note(l.localeName.split(RegExp('[-_]')).first) !=
                        null) ...[
                      Text(l.speciesEditorialNotes),
                      Text(
                        taxon.note(l.localeName.split(RegExp('[-_]')).first)!,
                      ),
                    ],
                  ],
                  if ((taxon.data['source_conflicts']! as List).isNotEmpty)
                    Text(l.speciesConflict),
                  const SizedBox(height: 16),
                  Text(
                    l.speciesClassification,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (
                    var index = 0;
                    index < speciesClassificationKeys.length;
                    index++
                  )
                    if (classification[speciesClassificationKeys[index]]
                        case final String value)
                      Text('${labels[index]}: $value'),
                  const SizedBox(height: 16),
                  Text(
                    l.speciesSourceNames,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final alias in taxon.aliases)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${(alias['language']! as String).toUpperCase()}: ${alias['name']}',
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
    );
  }
}
