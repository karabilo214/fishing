import 'dart:convert';

/// Bundled source notices. This catalogue is information, never live data.
class DataSources {
  const new({
    required this.updatedAt,
    required this.introduction,
    required this.sections,
  });

  factory fromJson(String source) {
    final root = _object(jsonDecode(source));
    final updatedAt = _text(root['updated_at']);
    final date = DateTime.tryParse(updatedAt);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(updatedAt) ||
        date == null ||
        date.toIso8601String().substring(0, 10) != updatedAt) {
      throw const FormatException('Invalid sources date.');
    }
    final sectionIds = <String>{};
    final entryIds = <String>{};
    final sections = <DataSourceSection>[];
    for (final rawSection in _list(root['sections'])) {
      final section = _object(rawSection);
      final id = _text(section['id']);
      if (!sectionIds.add(id)) {
        throw const FormatException('Duplicate source section.');
      }
      final entries = <DataSourceEntry>[];
      for (final rawEntry in _list(section['entries'])) {
        final entry = _object(rawEntry);
        final entryId = _text(entry['id']);
        if (!entryIds.add(entryId)) {
          throw const FormatException('Duplicate source entry.');
        }
        final links = <DataSourceLink>[];
        for (final rawLink in _list(entry['links'])) {
          final link = _object(rawLink);
          final uri = Uri.tryParse(_text(link['url']));
          if (uri == null ||
              uri.scheme != 'https' ||
              uri.host.isEmpty ||
              uri.userInfo.isNotEmpty) {
            throw const FormatException('Invalid source link.');
          }
          links.add(DataSourceLink(label: _text(link['label']), url: uri));
        }
        entries.add(
          DataSourceEntry(
            id: entryId,
            name: _text(entry['name']),
            description: SourceTranslations.fromJson(entry['description']),
            license: entry['license'] == null
                ? null
                : SourceTranslations.fromJson(entry['license']),
            status: SourceTranslations.fromJson(entry['status']),
            links: List.unmodifiable(links),
          ),
        );
      }
      sections.add(
        DataSourceSection(
          id: id,
          title: SourceTranslations.fromJson(section['title']),
          entries: List.unmodifiable(entries),
        ),
      );
    }
    return DataSources(
      updatedAt: date,
      introduction: SourceTranslations.fromJson(root['introduction']),
      sections: List.unmodifiable(sections),
    );
  }

  final DateTime updatedAt;
  final SourceTranslations introduction;
  final List<DataSourceSection> sections;
}

class SourceTranslations {
  const new(this.values);

  factory fromJson(Object? raw) {
    final data = _object(raw);
    return SourceTranslations(
      Map.unmodifiable({
        for (final language in ['en', 'ru', 'uk', 'de'])
          language: _text(data[language]),
      }),
    );
  }

  final Map<String, String> values;

  String forLanguage(String language) => values[language] ?? values['en']!;
}

class DataSourceSection {
  const new({required this.id, required this.title, required this.entries});
  final String id;
  final SourceTranslations title;
  final List<DataSourceEntry> entries;
}

class DataSourceEntry {
  const new({
    required this.id,
    required this.name,
    required this.description,
    required this.status,
    required this.links,
    this.license,
  });
  final String id;
  final String name;
  final SourceTranslations description;
  final SourceTranslations? license;
  final SourceTranslations status;
  final List<DataSourceLink> links;
}

class DataSourceLink {
  const new({required this.label, required this.url});
  final String label;
  final Uri url;
}

Map<String, Object?> _object(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Source object required.');
  }
  return value;
}

List<Object?> _list(Object? value) {
  if (value is! List<Object?>) {
    throw const FormatException('Source list required.');
  }
  return value;
}

String _text(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Source text required.');
  }
  return value;
}
