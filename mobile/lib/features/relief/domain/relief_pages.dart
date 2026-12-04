import 'dart:convert';

/// Collects one immutable server projection before it may replace a saved copy.
class ReliefPages {
  new(this.body, this.dataset, this.scopeKey);
  final String body;
  final String dataset;
  final String scopeKey;
  static const int maximumBytes = 64 * 1024 * 1024;
  static const int maximumPages = 256;
  int _bytes = 0;
  int _pages = 0;
  final _features = <Object?>[];
  Map<String, Object?>? _first;
  int? nextOffset = 0;
  String? get revision => _first?['revision'] as String?;

  /// Unavailable pages discard all collected geometry.
  Map<String, Object?>? add(Map<String, Object?> page) {
    final bytes = utf8.encode(jsonEncode({'data': page})).length;
    if (nextOffset == null ||
        ++_pages > maximumPages ||
        bytes > 1024 * 1024 ||
        (_bytes += bytes) > maximumBytes ||
        page['schema_version'] != 'measured-relief-page/v1' ||
        page['waterbody_id'] != body ||
        page['dataset_id'] != dataset ||
        page['scope_key'] != scopeKey ||
        page['not_for_navigation'] != true ||
        page['offset'] != nextOffset ||
        page['features'] is! List<Object?>) {
      throw const FormatException('Invalid relief page');
    }
    final features = page['features']! as List<Object?>;
    if (page['status'] == 'revision_changed') {
      throw const FormatException('Relief revision changed during download');
    }
    if (page['status'] != 'current') {
      if (features.isNotEmpty || page['next_offset'] != null) {
        throw const FormatException(
          'Unavailable relief page contains geometry',
        );
      }
      nextOffset = null;
      return _envelope(page, null);
    }
    final manifest = page['manifest'];
    final total = page['total_features'];
    if (manifest is! Map<String, Object?> ||
        total is! int ||
        total < 0 ||
        total > 100000 ||
        features.length > 100 ||
        page['revision'] is! String ||
        page['built_at'] is! String) {
      throw const FormatException('Invalid relief page manifest');
    }
    if (_first case final first?) {
      if (page['revision'] != first['revision'] ||
          page['built_at'] != first['built_at'] ||
          total != first['total_features'] ||
          jsonEncode(manifest) != jsonEncode(first['manifest']) ||
          jsonEncode(page['scope']) != jsonEncode(first['scope'])) {
        throw const FormatException('Mixed relief pages');
      }
    } else {
      _first = page;
    }
    final end = _features.length + features.length;
    final next = page['next_offset'];
    if (end > total ||
        (next == null
            ? end != total
            : next is! int ||
                  next != end ||
                  features.isEmpty ||
                  end >= total)) {
      throw const FormatException('Incomplete relief page sequence');
    }
    _features.addAll(features);
    nextOffset = next as int?;
    if (nextOffset != null) return null;
    return _envelope(page, {
      ...manifest,
      'waterbody_id': body,
      'dataset_id': dataset,
      'revision': page['revision'],
      'not_for_navigation': true,
      if (scopeKey != 'waterbody') 'scope': page['scope'],
      'feature_collection': {
        'type': 'FeatureCollection',
        'features': _features,
      },
    });
  }

  Map<String, Object?> _envelope(
    Map<String, Object?> page,
    Map<String, Object?>? artifact,
  ) => {
    'schema_version': scopeKey == 'waterbody'
        ? 'measured-relief-snapshot/v1'
        : 'measured-relief-snapshot/v2',
    'waterbody_id': body,
    'dataset_id': dataset,
    'scope_key': scopeKey,
    'scope': page['scope'],
    'not_for_navigation': true,
    'status': page['status'],
    'revision': page['revision'],
    'built_at': page['built_at'],
    'artifact': artifact,
  };
}
