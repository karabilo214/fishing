import 'dart:convert';
import 'dart:io' show gzip;

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';

Map<String, Object?> speciesFixture({
  String id = '00000000-0000-4000-8000-000000000001',
  String scientific = 'Perca exemplaris',
  String? local = 'Рыба-пример',
}) {
  final value = <String, Object?>{
    'id': id,
    'scientific_name': scientific,
    'classification': {for (final key in speciesClassificationKeys) key: null},
    'aliases': <Object?>[],
    'extinct': null,
    'extinction_status': 'unknown',
    'source_conflicts': <Object?>[],
    'source_records': [
      <String, Object?>{
        'id': 'col:317005:TEST1',
        'source_id': 'species_col_base',
        'provider': 'col',
        'provider_version': '317005',
        'taxonomic_status': 'accepted',
        'accepted_name': scientific,
        'accepted_provider_id': 'TEST1',
        'source_locator':
            'https://api.checklistbank.org/dataset/317005/nameusage/TEST1',
        'asset_url': 'https://api.checklistbank.org/dataset/317005/nameusage/search?rank=species',
        'asset_sha256': 'a' * 64,
        'fetched_at': '2026-12-03T00:00:00Z',
        'source_review_status': 'source_catalog_entry',
        'license': 'CC BY 4.0',
        'rights': 'open_license',
        'rights_url': 'https://creativecommons.org/licenses/by/4.0/',
        'attribution': 'Synthetic source fixture',
        'doi': null,
        'dataset_title': 'Synthetic catalog',
        'dataset_version': '1',
        'rights_review': 'fixture_only',
        'permission_status': null,
        'permission_reference': null,
      },
    ],
  };
  value['aliases'] = local == null
      ? <Object?>[]
      : [
          {
            'language': 'ru',
            'name': local,
            'source_ids': ['col:317005:TEST1'],
          },
          {
            'language': 'ru',
            'name': 'Второе имя',
            'source_ids': ['col:317005:TEST1'],
          },
        ];
  return value;
}

Map<String, Object?> speciesMetadata(List<Map<String, Object?>> rows) {
  final lines = rows.map((value) => '${speciesCanonicalJson(value)}\n').join();
  final bytes = utf8.encode(lines);
  final hash = sha256.convert(bytes).toString();
  final source =
      (rows.isEmpty ? speciesFixture() : rows.first)['source_records']! as List;
  final record = source.first as Map<String, Object?>;
  return {
    'schema_version': 'species-catalog/v1',
    'version': hash,
    'content_sha256': hash,
    'digest_algorithm': 'sha256-canonical-json-lines/v1',
    'count': rows.length,
    'published_at': '2026-12-03T00:00:00Z',
    'scope': 'taxonomy_name_aliases_only',
    'page_limit': 500,
    'canonical_bytes': bytes.length,
    'canonical_gzip_bytes': gzip.encode(bytes).length,
    'sources': [
      {
        for (final key in speciesCatalogSourceKeys)
          key: key == 'id' ? record['source_id'] : record[key],
      },
    ],
  };
}
