// Localized source facts retain formatter indentation in nested widgets.
// ignore_for_file: lines_longer_than_80_chars
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/species/presentation/species_screen.dart';
import 'package:fishtactix/features/species/presentation/species_source_link.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class SpeciesDetailsScreen extends ConsumerWidget {
  const new({required this.speciesId, this.openLink, super.key});
  final String speciesId;
  final Future<bool> Function(Uri uri)? openLink;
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
                return Center(child: Text(l.speciesUnavailable));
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
                  Text(
                    speciesLocalLabel(taxon, l.localeName),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  SelectableText(
                    '${l.speciesScientificName}: ${taxon.scientificName}',
                  ),
                  if (taxon
                      .names(l.localeName.split(RegExp('[-_]')).first)
                      .isEmpty)
                    Text(l.speciesNoLocalName),
                  Text(l.speciesScopeNotice),
                  if (taxon.data['editorial'] != null &&
                      speciesObject(taxon.data['editorial'])['provenance'] !=
                          null) ...[
                    if (editorialNames != null) ...[
                      Text(
                        l.speciesEditorialNames,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        editorialNames.isEmpty
                            ? l.speciesNoLocalName
                            : editorialNames.join(' / '),
                      ),
                    ],
                    if (taxon.note(l.localeName.split(RegExp('[-_]')).first) !=
                        null) ...[
                      Text(l.speciesEditorialNotes),
                      Text(
                        taxon.note(l.localeName.split(RegExp('[-_]')).first)!,
                      ),
                    ],
                    Text(
                      '${l.speciesEditorialSource}: ${speciesObject(speciesObject(taxon.data['editorial'])['provenance'])['revision']}',
                    ),
                  ],
                  if ((taxon.data['source_conflicts']! as List).isNotEmpty)
                    Text(l.speciesConflict),
                  Text(
                    taxon.data['extinction_status'] == 'reported_extant'
                        ? l.speciesReportedExtant
                        : l.speciesExtinctionUnknown,
                  ),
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
                    Text(
                      '${labels[index]}: ${classification[speciesClassificationKeys[index]] ?? l.noData}',
                    ),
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
                          Text(
                            (alias['source_ids']! as List).join(', '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  Text(
                    l.speciesSources,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final raw
                      in taxon.data['source_records']! as List<Object?>)
                    Builder(
                      builder: (context) {
                        final source = speciesObject(raw);
                        final extra = {
                          l.speciesTaxonomicStatus: source['taxonomic_status'],
                          l.speciesAcceptedName: source['accepted_name'],
                          l.speciesReviewStatus: source['source_review_status'],
                          l.speciesPermission: source['permission_reference'],
                          'DOI': source['doi'],
                        };
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '${source['provider']} · ${source['provider_version']}',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                SelectableText(
                                  '${l.speciesSourceRecord}: ${source['id']}',
                                ),
                                if (source['attribution'] != null)
                                  Text(
                                    '${l.speciesAttribution}: ${source['attribution']}',
                                  ),
                                Text(
                                  '${l.speciesLicense}: ${source['license'] ?? l.noData} · ${source['rights']}',
                                ),
                                Text(
                                  '${l.speciesRetrieved}: ${DateFormat.yMd(l.localeName).add_Hm().format(DateTime.parse(source['fetched_at']! as String).toLocal())}',
                                ),
                                SpeciesSourceLink(
                                  url: source['source_locator']! as String,
                                  label: l.speciesSourceLink,
                                  launch: openLink,
                                ),
                                SpeciesSourceLink(
                                  url: source['rights_url']! as String,
                                  label: l.speciesRightsLink,
                                  launch: openLink,
                                ),
                                ExpansionTile(
                                  title: Text(l.speciesSources),
                                  children: [
                                    for (final entry in extra.entries)
                                      if (entry.value != null)
                                        Text('${entry.key}: ${entry.value}'),
                                    if (source['dataset_title'] != null)
                                      Text(source['dataset_title']! as String),
                                    if (source['dataset_version'] != null)
                                      Text(
                                        '${l.speciesSourceVersion}: ${source['dataset_version']}',
                                      ),
                                    Text(source['rights_review']! as String),
                                    if (source['permission_status'] != null)
                                      Text(
                                        source['permission_status']! as String,
                                      ),
                                    if (source['accepted_provider_id'] != null)
                                      Text(
                                        '${l.speciesSourceRecord}: ${source['accepted_provider_id']}',
                                      ),
                                    SelectableText(
                                      source['asset_sha256']! as String,
                                    ),
                                    SpeciesSourceLink(
                                      url: source['asset_url']! as String,
                                      label: l.speciesAssetLink,
                                      launch: openLink,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ExpansionTile(
                    title: Text(l.speciesCatalogVersion),
                    children: [
                      SelectableText(entry.metadata.version),
                      Text(
                        '${l.speciesPublished}: ${DateFormat.yMd(l.localeName).add_Hm().format(entry.metadata.publishedAt.toLocal())}',
                      ),
                      Text(
                        '${l.speciesSaved}: ${DateFormat.yMd(l.localeName).add_Hm().format(entry.downloadedAt.toLocal())}',
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
    );
  }
}
