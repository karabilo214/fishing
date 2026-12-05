import 'package:fishtactix/features/legal/data/data_sources_repository.dart';
import 'package:fishtactix/features/legal/domain/data_sources.dart';
import 'package:fishtactix/features/species/data/species_photos.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class SourcesLicensesScreen extends StatefulWidget {
  const new({this.openLink, super.key});

  final Future<bool> Function(Uri)? openLink;

  @override
  State<SourcesLicensesScreen> createState() => _SourcesLicensesScreenState();
}

class _SourcesLicensesScreenState extends State<SourcesLicensesScreen> {
  AssetBundle? _bundle;
  Future<DataSources>? _sources;
  Future<Map<String, SpeciesPhoto>>? _photos;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bundle = DefaultAssetBundle.of(context);
    if (_bundle != bundle) {
      _bundle = bundle;
      _sources = DataSourcesRepository(bundle).load();
      _photos = SpeciesPhotos.load(bundle);
    }
  }

  Future<void> _open(Uri uri) async {
    var opened = false;
    try {
      opened =
          await (widget.openLink?.call(uri) ??
              launchUrl(uri, mode: LaunchMode.externalApplication));
    } on Object {
      // Display only a generic message, without logging URL or platform data.
    }
    if (!opened && mounted) {
      final language = Localizations.localeOf(context).languageCode;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_strings(language).linkFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final strings = _strings(language);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.sourcesTitle)),
      body: SafeArea(
        child: FutureBuilder<DataSources>(
          future: _sources,
          builder: (context, snapshot) {
            final sources = snapshot.data;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                FilledButton.icon(
                  key: const ValueKey('sources-website'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: () => _open(
                    Uri.parse(
                      'https://fishtactix.com/sources'
                      '${language == 'en' ? '' : '/$language'}',
                    ),
                  ),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(l10n.sourcesWebsite),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const ValueKey('sources-software-licenses'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: () => showLicensePage(
                    context: context,
                    applicationName: 'FishTactix',
                  ),
                  icon: const Icon(Icons.description_outlined),
                  label: Text(l10n.softwareLicenses),
                ),
                const SizedBox(height: 24),
                if (snapshot.hasError)
                  Semantics(liveRegion: true, child: Text(strings.loadFailed))
                else if (sources == null)
                  Semantics(liveRegion: true, child: Text(l10n.loading))
                else ...[
                  Text(
                    '${strings.updated}: '
                    '${DateFormat.yMMMd(language).format(sources.updatedAt)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  for (final section in sources.sections) ...[
                    const SizedBox(height: 24),
                    Semantics(
                      header: true,
                      child: Text(
                        section.title.forLanguage(language),
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final entry in section.entries)
                      Card(
                        key: ValueKey('source-${entry.id}'),
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  entry.name,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                              const SizedBox(height: 8),

                              if (entry.license != null)
                                Text(entry.license!.forLanguage(language)),
                              for (final link in entry.links)
                                Semantics(
                                  link: true,
                                  child: TextButton.icon(
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(56, 56),
                                    ),
                                    onPressed: () => _open(link.url),
                                    icon: const Icon(Icons.open_in_new),
                                    label: Text(link.label),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
                FutureBuilder<Map<String, SpeciesPhoto>>(
                  future: _photos,
                  builder: (context, snapshot) {
                    final photos = snapshot.data;
                    if (photos == null || photos.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return ExpansionTile(
                      title: Text(l10n.speciesPhotoCredits),
                      children: [
                        for (final photo in photos.values)
                          ListTile(
                            title: Text(photo.scientificName),
                            subtitle: Text(
                              [
                                if (photo.requiresAttribution &&
                                    photo.title != photo.scientificName)
                                  photo.title,
                                photo.credit,
                                if (photo.requiresAttribution)
                                  strings.photoChanges,
                                if (photo.requiresAttribution &&
                                    photo.orientationAdjusted)
                                  strings.photoOrientation,
                              ].join('\n'),
                            ),
                            onTap: () => _open(photo.source),
                            trailing: TextButton(
                              onPressed: () => _open(photo.licenseUrl),
                              child: Text(photo.license),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

typedef _Strings = ({
  String updated,
  String loadFailed,
  String linkFailed,
  String photoChanges,
  String photoOrientation,
});

_Strings _strings(String language) => switch (language) {
  'ru' => (
    updated: 'Обновлено',
    loadFailed: 'Не удалось прочитать встроенный список источников.',
    linkFailed: 'Не удалось открыть ссылку.',
    photoChanges: 'Кадр обрезан, фон удалён.',
    photoOrientation: 'Ориентация изменена.',
  ),
  'uk' => (
    updated: 'Оновлено',
    loadFailed: 'Не вдалося прочитати вбудований список джерел.',
    linkFailed: 'Не вдалося відкрити посилання.',
    photoChanges: 'Кадр обрізано, тло видалено.',
    photoOrientation: 'Орієнтацію змінено.',
  ),
  'de' => (
    updated: 'Aktualisiert',
    loadFailed: 'Die integrierte Quellenliste konnte nicht geladen werden.',
    linkFailed: 'Der Link konnte nicht geöffnet werden.',
    photoChanges: 'Bild zugeschnitten und Hintergrund entfernt.',
    photoOrientation: 'Ausrichtung geändert.',
  ),
  _ => (
    updated: 'Updated',
    loadFailed: 'The bundled source list could not be loaded.',
    linkFailed: 'The link could not be opened.',
    photoChanges: 'Cropped and background removed.',
    photoOrientation: 'Orientation adjusted.',
  ),
};
