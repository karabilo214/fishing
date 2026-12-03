/// An attribution for a name explicitly supplied by a source dataset.
class WaterbodyNameSource {
  const new({
    required this.id,
    required this.record,
    required this.licence,
    required this.attribution,
  });

  factory fromJson(Map<String, Object?> json) {
    String field(String key) {
      final value = json[key];
      if (value is! String || value.trim().isEmpty) {
        throw const FormatException('Invalid waterbody name provenance.');
      }
      return value;
    }

    return WaterbodyNameSource(
      id: field('id'),
      record: field('record'),
      licence: field('licence'),
      attribution: field('attribution'),
    );
  }

  final String id;
  final String record;
  final String licence;
  final String attribution;
}

/// Source-backed language variants; the original name stays a separate field.
/// Missing variants never fall back to another language or a transliteration.
class WaterbodyNames {
  const new({
    this.values = const {},
    this.sources = const {},
    this.projected = false,
  });

  factory fromJson(Map<String, Object?> json) {
    if (!json.containsKey('names')) return const WaterbodyNames();
    final names = json['names'];
    final provenance = json['name_sources'];
    if (names is! Map<String, Object?> ||
        provenance != null && provenance is! Map<String, Object?>) {
      throw const FormatException('Invalid waterbody name variants.');
    }
    final values = <String, String>{};
    final sources = <String, WaterbodyNameSource>{};
    for (final language in languages) {
      final name = names[language];
      if (name == null) continue;
      if (name is! String || name.trim().isEmpty) {
        throw const FormatException('Invalid waterbody name variant.');
      }
      final source = (provenance as Map<String, Object?>?)?[language];
      if (source is! Map<String, Object?>) {
        throw const FormatException('Missing waterbody name provenance.');
      }
      values[language] = name;
      sources[language] = WaterbodyNameSource.fromJson(source);
    }
    return WaterbodyNames(
      values: Map.unmodifiable(values),
      sources: Map.unmodifiable(sources),
      projected: true,
    );
  }

  static const languages = ['en', 'de', 'ru', 'uk'];
  final Map<String, String> values;
  final Map<String, WaterbodyNameSource> sources;

  /// Present even when the new protocol reports no translated variants.
  final bool projected;

  String? resolve(String? original, String locale) {
    final language = locale.toLowerCase().split(RegExp('[-_]')).first;
    return values[language] ??
        (original?.trim().isNotEmpty == true ? original : null);
  }
}
