import 'package:fishtactix/features/tackle/domain/tackle_item.dart';

/// Public labels never change the seven persisted category identifiers.
class TackleCategoryCatalog {
  new(this.data) {
    Never invalid() =>
        throw const FormatException('Invalid category catalogue.');
    if (data.keys.toSet().difference({
          'schema_version',
          'version',
          'published_at',
          'categories',
          'fields',
        }).isNotEmpty ||
        data.length != 5 ||
        data['schema_version'] != 'tackle-catalog/v2') {
      invalid();
    }
    final version = data['version'];
    if (version != null &&
        (version is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(version))) {
      invalid();
    }
    if (version == null
        ? data['published_at'] != null
        : DateTime.tryParse(data['published_at'] as String? ?? '')?.isUtc !=
              true) {
      invalid();
    }
    final rows = data['categories'];
    if (rows is! List<Object?> || rows.length != 7) invalid();
    final seen = <String>{};
    final positions = <int>{};
    for (final raw in rows) {
      if (raw is! Map<String, Object?> ||
          raw.length != 3 ||
          !raw.keys.toSet().containsAll(['id', 'labels', 'position'])) {
        invalid();
      }
      final row = raw;
      final id = row['id'];
      final position = row['position'];
      final labels = row['labels'];
      if (id is! String ||
          !TackleCategory.values.any((v) => v.name == id) ||
          !seen.add(id) ||
          position is! int ||
          position < 0 ||
          position > 6 ||
          !positions.add(position)) {
        invalid();
      }
      if (labels is! Map<String, Object?> ||
          labels.length != 4 ||
          !labels.keys.toSet().containsAll(['en', 'de', 'ru', 'uk']) ||
          labels.values.any((v) => v is! String || v.trim().isEmpty)) {
        invalid();
      }
    }
    if (data['fields'] is! List<Object?>) invalid();
  }
  final Map<String, Object?> data;
  String? get version => data['version'] as String?;
  List<Map<String, Object?>> get rows =>
      (data['categories']! as List).cast<Map<String, Object?>>();
  List<TackleCategory> get ordered =>
      (rows.toList()..sort(
            (a, b) => (a['position']! as int).compareTo(b['position']! as int),
          ))
          .map((row) => TackleCategory.values.byName(row['id']! as String))
          .toList();
  String? label(TackleCategory category, String locale) {
    final language = locale.split(RegExp('[-_]')).first;
    final row = rows.where((r) => r['id'] == category.name).firstOrNull;
    return (row?['labels'] as Map<String, Object?>?)?[language] as String?;
  }
}
