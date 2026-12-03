import 'dart:convert';

final _sha = RegExp(r'^[0-9a-f]{64}$');
final _uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
const speciesClassificationKeys = [
  'kingdom',
  'phylum',
  'class',
  'order',
  'family',
  'genus',
];
const speciesSourceKeys = [
  'id',
  'source_id',
  'provider',
  'provider_version',
  'taxonomic_status',
  'accepted_name',
  'accepted_provider_id',
  'source_locator',
  'asset_url',
  'asset_sha256',
  'fetched_at',
  'source_review_status',
  'license',
  'rights',
  'rights_url',
  'attribution',
  'doi',
  'dataset_title',
  'dataset_version',
  'rights_review',
  'permission_status',
  'permission_reference',
];
const speciesCatalogSourceKeys = [
  'id',
  'provider',
  'provider_version',
  'license',
  'rights',
  'rights_url',
  'attribution',
  'doi',
  'dataset_title',
  'dataset_version',
  'rights_review',
  'permission_status',
  'permission_reference',
];
const speciesSourceNullable = [
  'accepted_name',
  'accepted_provider_id',
  'license',
  'attribution',
  'doi',
  'dataset_title',
  'dataset_version',
  'permission_status',
  'permission_reference',
];

Never _invalid() => throw const FormatException('Invalid species catalog.');
Map<String, Object?> speciesObject(Object? value) {
  if (value is! Map<String, Object?>) _invalid();
  return value;
}

List<Object?> _list(Object? value) {
  if (value is! List<Object?>) _invalid();
  return value;
}

String _text(Object? value) {
  if (value is! String || value.trim().isEmpty) _invalid();
  return value;
}

void _keys(Map<String, Object?> value, List<String> expected) {
  if (value.length != expected.length || !expected.every(value.containsKey)) {
    _invalid();
  }
}

/// Exact protocol canonicalization; aliases/source arrays retain source order.
String speciesCanonicalJson(Map<String, Object?> value) {
  Object? canonical(Object? item) {
    if (item is Map<String, Object?>) {
      final keys = item.keys.toList()..sort();
      if (keys.any((key) => key.codeUnits.any((unit) => unit > 127))) {
        _invalid();
      }
      return {for (final key in keys) key: canonical(item[key])};
    }
    if (item is List<Object?>) {
      return [for (final child in item) canonical(child)];
    }
    if (item == null || item is String || item is bool || item is int) {
      return item;
    }
    _invalid();
  }

  return jsonEncode(canonical(value));
}

Uri? speciesSourceUrl(Object? value) {
  if (value == null) return null;
  if (value is! String) _invalid();
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      !const {
        'api.checklistbank.org',
        'www.fishbase.se',
        'data.source.coop',
        'creativecommons.org',
        'fishbaseapi.readme.io',
      }.contains(uri.host) ||
      uri.hasFragment ||
      RegExp(r'^\d+(?:\.\d+){3}$').hasMatch(uri.host) ||
      uri.host.contains(':')) {
    _invalid();
  }
  return uri;
}

void _source(Map<String, Object?> data, {bool catalog = false}) {
  _keys(data, catalog ? speciesCatalogSourceKeys : speciesSourceKeys);
  for (final entry in data.entries) {
    if (entry.value == null && speciesSourceNullable.contains(entry.key)) {
      continue;
    }
    _text(entry.value);
  }
  for (final key
      in catalog
          ? ['rights_url']
          : ['source_locator', 'asset_url', 'rights_url']) {
    speciesSourceUrl(data[key]);
  }
  if (!catalog) {
    if (!_sha.hasMatch(data['asset_sha256']! as String) ||
        DateTime.tryParse(data['fetched_at']! as String)?.isUtc != true) {
      _invalid();
    }
  }
}

class SpeciesCatalogMetadata {
  new(this.data) {
    _keys(data, [
      'schema_version',
      'version',
      'content_sha256',
      'digest_algorithm',
      'count',
      'published_at',
      'sources',
      'scope',
      'page_limit',
      'canonical_bytes',
      'canonical_gzip_bytes',
      if (data['schema_version'] == 'species-catalog/v2') 'source_version',
    ]);
    if (!const [
          'species-catalog/v1',
          'species-catalog/v2',
        ].contains(data['schema_version']) ||
        data['schema_version'] == 'species-catalog/v2' &&
            (data['source_version'] is! String ||
                !_sha.hasMatch(data['source_version']! as String)) ||
        data['digest_algorithm'] != 'sha256-canonical-json-lines/v1' ||
        data['scope'] != 'taxonomy_name_aliases_only' ||
        data['version'] is! String ||
        !_sha.hasMatch(data['version']! as String) ||
        data['content_sha256'] != data['version'] ||
        data['count'] is! int ||
        (data['count']! as int) < 0 ||
        data['page_limit'] != 500 ||
        data['canonical_bytes'] is! int ||
        (data['canonical_bytes']! as int) < 0 ||
        data['canonical_gzip_bytes'] is! int ||
        (data['canonical_gzip_bytes']! as int) < 0 ||
        DateTime.tryParse(data['published_at'] as String? ?? '')?.isUtc !=
            true) {
      _invalid();
    }
    for (final source in _list(data['sources'])) {
      _source(speciesObject(source), catalog: true);
    }
  }
  final Map<String, Object?> data;
  String get version => data['version']! as String;
  bool get isV2 => data['schema_version'] == 'species-catalog/v2';
  int get count => data['count']! as int;
  DateTime get publishedAt => DateTime.parse(data['published_at']! as String);
}

class SpeciesTaxon {
  new(this.data) {
    _keys(data, [
      'id',
      'scientific_name',
      'classification',
      'aliases',
      'extinct',
      'extinction_status',
      'source_conflicts',
      'source_records',
      if (data.containsKey('editorial')) 'editorial',
    ]);
    if (data.containsKey('editorial')) {
      _editorial(speciesObject(data['editorial']));
    }
    if (data['id'] is! String || !_uuid.hasMatch(data['id']! as String)) {
      _invalid();
    }
    _text(data['scientific_name']);
    final classification = speciesObject(data['classification']);
    _keys(classification, speciesClassificationKeys);
    for (final value in classification.values) {
      if (value != null) _text(value);
    }
    final sourceIds = <String>{};
    for (final source in _list(data['source_records'])) {
      final record = speciesObject(source);
      _source(record);
      if (!sourceIds.add(record['id']! as String)) _invalid();
    }
    if (sourceIds.isEmpty) _invalid();
    for (final alias in _list(data['aliases'])) {
      final value = speciesObject(alias);
      _keys(value, ['language', 'name', 'source_ids']);
      if (!const ['en', 'de', 'ru', 'uk'].contains(value['language'])) {
        _invalid();
      }
      _text(value['name']);
      final ids = _list(value['source_ids']);
      if (ids.isEmpty || ids.any((id) => !sourceIds.contains(id))) _invalid();
    }
    if (data['extinct'] != null && data['extinct'] != false ||
        !const [
          'unknown',
          'reported_extant',
        ].contains(data['extinction_status'])) {
      _invalid();
    }
    for (final conflict in _list(data['source_conflicts'])) {
      final value = speciesObject(conflict);
      _keys(value, ['kind', 'status', 'source_ids']);
      if (value['kind'] != 'source_metadata_disagreement' ||
          value['status'] != 'unresolved' ||
          _list(value['source_ids']).any((id) => !sourceIds.contains(id))) {
        _invalid();
      }
    }
    speciesCanonicalJson(data);
  }
  final Map<String, Object?> data;
  String get id => data['id']! as String;
  String get scientificName => data['scientific_name']! as String;
  List<Map<String, Object?>> get aliases => [
    for (final value in data['aliases']! as List<Object?>) speciesObject(value),
  ];
  String get searchText => [
    scientificName,
    ...aliases.map((value) => value['name']! as String),
    for (final lang in const ['en', 'de', 'ru', 'uk']) ...?editorialNames(lang),
  ].join('\n').toLowerCase();
  List<String>? editorialNames(String language) {
    final editorial = data['editorial'];
    if (editorial == null) return null;
    final names = speciesObject(speciesObject(editorial)['names'])[language];
    return names == null ? null : List<String>.from(names as List);
  }

  String? note(String language) => data['editorial'] == null
      ? null
      : speciesObject(speciesObject(data['editorial'])['notes'])[language]
            as String?;
  List<String> names(String language) =>
      editorialNames(language) ??
      aliases
          .where((value) => value['language'] == language)
          .map((value) => value['name']! as String)
          .toSet()
          .toList();
}

void _editorial(Map<String, Object?> value) {
  _keys(value, ['names', 'notes', 'provenance']);
  for (final key in ['names', 'notes']) {
    final map = speciesObject(value[key]);
    _keys(map, ['en', 'de', 'ru', 'uk']);
    for (final item in map.values) {
      if (item == null) continue;
      if (key == 'notes') {
        _text(item);
      } else {
        _list(item).forEach(_text);
      }
    }
  }
  if (value['provenance'] == null &&
      [
        'names',
        'notes',
      ].any((key) => speciesObject(value[key]).values.any((v) => v != null))) {
    _invalid();
  }
  if (value['provenance'] != null) {
    final provenance = speciesObject(value['provenance']);
    _keys(provenance, ['kind', 'revision', 'published_at']);
    if (provenance['kind'] != 'fishtactix_editorial' ||
        provenance['revision'] is! String ||
        !_uuid.hasMatch(provenance['revision']! as String) ||
        DateTime.tryParse(provenance['published_at'] as String? ?? '')?.isUtc !=
            true) {
      _invalid();
    }
  }
}

class SpeciesSelection {
  const new({
    required this.speciesId,
    required this.scientificName,
    required this.catalogVersion,
  });
  final String speciesId;
  final String scientificName;
  final String catalogVersion;
}

class SpeciesCatalogStatus {
  const new({
    this.active,
    this.phase = 'idle',
    this.errorCode,
    this.received = 0,
    this.downloadedAt,
  });
  final SpeciesCatalogMetadata? active;
  final String phase;
  final String? errorCode;
  final int received;
  final DateTime? downloadedAt;
}
