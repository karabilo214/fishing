// Localized declarative widgets retain readable formatter layout.
// ignore_for_file: lines_longer_than_80_chars
import 'package:fishtactix/core/widgets/information_notice.dart';
// Localized summaries retain formatter indentation inside slivers.
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/species/presentation/species_details_screen.dart';
import 'package:fishtactix/features/species/presentation/species_portrait.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

String speciesLocalLabel(SpeciesTaxon taxon, String language) {
  final languageCode = language.split(RegExp('[-_]')).first;
  final preferred = anglingDisplayName(taxon.scientificName, languageCode);
  if (preferred != null) return preferred;
  final names = taxon.names(languageCode);
  return names.isEmpty ? taxon.scientificName : names.join(' / ');
}

class SpeciesScreen extends ConsumerStatefulWidget {
  const new({this.selectionMode = false, this.water, super.key});
  final bool selectionMode;
  final AnglingWater? water;
  @override
  ConsumerState<SpeciesScreen> createState() => _SpeciesScreenState();
}

class _SpeciesScreenState extends ConsumerState<SpeciesScreen> {
  AnglingWater selectedWater = AnglingWater.freshwater;
  String query = '';
  int limit = 100;

  String _groupLabel(AppLocalizations l, FreshwaterFishGroup group) =>
      switch (group) {
        FreshwaterFishGroup.predators => l.speciesPredators,
        FreshwaterFishGroup.carp => l.speciesCarp,
        FreshwaterFishGroup.coarse => l.speciesCoarse,
        FreshwaterFishGroup.river => l.speciesRiver,
        FreshwaterFishGroup.salmonids => l.speciesSalmonids,
        FreshwaterFishGroup.whitefish => l.speciesWhitefish,
        FreshwaterFishGroup.other => l.speciesOther,
      };

  Map<FreshwaterFishGroup?, List<SpeciesTaxon>> _sections(
    List<SpeciesTaxon> items,
    AnglingWater water,
  ) {
    if (water == AnglingWater.sea || query.trim().isNotEmpty) {
      return {null: items};
    }
    final groups = <FreshwaterFishGroup?, List<SpeciesTaxon>>{
      for (final group in FreshwaterFishGroup.values) group: [],
    };
    for (final taxon in items) {
      groups[freshwaterAnglingGroup(taxon.scientificName)]?.add(taxon);
    }
    groups.removeWhere((_, species) => species.isEmpty);
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final catalog = ref.watch(speciesCatalogProvider);
    final water = widget.water ?? selectedWater;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.speciesTitle),
        actions: [
          IconButton(
            key: const ValueKey('species-download'),
            tooltip: catalog.asData?.value.active == null
                ? l.speciesDownload
                : l.speciesRefresh,
            onPressed: catalog.asData?.value.phase == 'downloading'
                ? null
                : () => ref.read(speciesRepositoryProvider).download(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(child: Text(l.speciesDownloadFailed)),
        data: (status) {
          final metadata = status.active;
          final downloading = status.phase == 'downloading';
          final items = ref.watch(
            speciesSearchProvider((
              query: query,
              limit: limit,
              water: water,
              languageCode: Localizations.localeOf(context).languageCode,
            )),
          );
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (metadata == null) Text(l.speciesNotDownloaded),
                      if (metadata != null)
                        InformationNotice(
                          text:
                              '${l.speciesSaved}${status.downloadedAt == null ? '' : ': ${DateFormat.yMd(l.localeName).add_Hm().format(status.downloadedAt!.toLocal())}'}',
                        ),
                      if (downloading) ...[
                        const LinearProgressIndicator(),
                        Text(l.speciesDownloading),
                        Text('${status.received}'),
                      ],
                      if (status.phase == 'failed')
                        Text(l.speciesDownloadFailed),
                      if (widget.water == null && metadata != null) ...[
                        SegmentedButton<AnglingWater>(
                          segments: [
                            ButtonSegment(
                              value: AnglingWater.freshwater,
                              label: Text(l.speciesFreshwater),
                            ),
                            ButtonSegment(
                              value: AnglingWater.sea,
                              label: Text(l.speciesSea),
                            ),
                          ],
                          selected: {selectedWater},
                          onSelectionChanged: (value) => setState(() {
                            selectedWater = value.single;
                            limit = 100;
                          }),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        key: const ValueKey('species-search'),
                        decoration: InputDecoration(
                          labelText: l.speciesSearch,
                          prefixIcon: const Icon(Icons.search),
                        ),
                        onChanged: (value) => setState(() {
                          query = value;
                          limit = 100;
                        }),
                      ),
                    ],
                  ),
                ),
              ),
              if (metadata != null)
                ...items.when(
                  loading: () => [
                    const SliverToBoxAdapter(
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ],
                  error: (_, _) => [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(l.speciesDownloadFailed),
                      ),
                    ),
                  ],
                  data: (page) =>
                      page.items.isNotEmpty &&
                          page.catalogVersion != metadata.version
                      ? [const SliverToBoxAdapter(child: SizedBox.shrink())]
                      : [
                          if (page.items.isEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(l.speciesNoMatches),
                              ),
                            ),
                          for (final MapEntry(:key, :value) in _sections(
                            page.items,
                            water,
                          ).entries) ...[
                            if (key != null)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    4,
                                  ),
                                  child: Text(
                                    _groupLabel(l, key),
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                ),
                              ),
                            SliverList.builder(
                              itemCount: value.length,
                              itemBuilder: (context, index) {
                                final taxon = value[index];
                                return Card(
                                  child: InkWell(
                                    key: ValueKey('species-${taxon.id}'),
                                    onTap: () async {
                                      if (widget.selectionMode) {
                                        Navigator.pop(
                                          context,
                                          SpeciesSelection(
                                            speciesId: taxon.id,
                                            scientificName:
                                                taxon.scientificName,
                                            catalogVersion:
                                                page.catalogVersion!,
                                          ),
                                        );
                                      } else {
                                        await Navigator.push<void>(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                SpeciesDetailsScreen(
                                                  speciesId: taxon.id,
                                                ),
                                          ),
                                        );
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Row(
                                        children: [
                                          SpeciesPortrait(
                                            scientificName:
                                                taxon.scientificName,
                                            iconSize: 28,
                                            width: 64,
                                            height: 36,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  speciesLocalLabel(
                                                    taxon,
                                                    l.localeName,
                                                  ),
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium,
                                                ),
                                                Text(taxon.scientificName),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                          if (page.hasMore)
                            SliverToBoxAdapter(
                              child: TextButton(
                                onPressed: () => setState(() => limit += 100),
                                child: Text(l.speciesMore),
                              ),
                            ),
                        ],
                ),
              const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
            ],
          );
        },
      ),
    );
  }
}
