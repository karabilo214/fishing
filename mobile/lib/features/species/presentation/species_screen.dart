// Localized declarative widgets retain readable formatter layout.
// ignore_for_file: lines_longer_than_80_chars
import 'package:fishtactix/core/widgets/information_notice.dart';
import 'package:fishtactix/features/bite_index/presentation/bite_index_label.dart';
// Localized summaries retain formatter indentation inside slivers.
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/species/presentation/species_details_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

String speciesLocalLabel(SpeciesTaxon taxon, String language) {
  final names = taxon.names(language.split(RegExp('[-_]')).first);
  return names.isEmpty ? taxon.scientificName : names.join(' / ');
}

class SpeciesScreen extends ConsumerStatefulWidget {
  const new({this.selectionMode = false, super.key});
  final bool selectionMode;
  @override
  ConsumerState<SpeciesScreen> createState() => _SpeciesScreenState();
}

class _SpeciesScreenState extends ConsumerState<SpeciesScreen> {
  String query = '';
  int limit = 100;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final catalog = ref.watch(speciesCatalogProvider);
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
            speciesSearchProvider((query: query, limit: limit)),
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
                          SliverList.builder(
                            itemCount: page.items.length,
                            itemBuilder: (context, index) {
                              final taxon = page.items[index];
                              return Card(
                                child: InkWell(
                                  key: ValueKey('species-${taxon.id}'),
                                  onTap: () async {
                                    if (widget.selectionMode) {
                                      Navigator.pop(
                                        context,
                                        SpeciesSelection(
                                          speciesId: taxon.id,
                                          scientificName: taxon.scientificName,
                                          catalogVersion: page.catalogVersion!,
                                        ),
                                      );
                                    } else {
                                      await Navigator.push<void>(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => SpeciesDetailsScreen(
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
                                        const FishIcon(size: 28),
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
                                                overflow: TextOverflow.ellipsis,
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
