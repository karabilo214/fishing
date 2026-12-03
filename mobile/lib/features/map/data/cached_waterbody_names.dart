import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/map/domain/waterbody_names.dart';

/// Joins existing public JSON projections, without network or a new schema.
/// Favourites store identities and originals; language variants live in these
/// source caches and are never copied into historical fishing-session inputs.
class CachedWaterbodyNames {
  const new(this.db);
  final AppDatabase db;

  Future<Map<String, WaterbodyNames>> read(
    Iterable<String> waterbodyIds,
  ) async {
    final ids = waterbodyIds.toSet();
    if (ids.isEmpty) return const {};
    final found = <String, ({DateTime at, WaterbodyNames names})>{};
    void accept(String id, DateTime at, Map<String, Object?> json) {
      if (!ids.contains(id)) return;
      try {
        final names = WaterbodyNames.fromJson(json);
        if (!names.projected || found[id]?.at.isAfter(at) == true) return;
        found[id] = (at: at, names: names);
      } on FormatException {
        // A damaged optional name cache must not hide the saved favourite.
      }
    }

    final nearby = await (db.select(
      db.weatherSnapshots,
    )..where((row) => row.kind.equals('nearby_waterbodies'))).getSingleOrNull();
    if (nearby != null) {
      try {
        final json = jsonDecode(nearby.payload);
        if (json is Map<String, Object?> && json['items'] is List<Object?>) {
          for (final item in json['items']! as List<Object?>) {
            if (item is Map<String, Object?> && item['id'] is String) {
              accept(item['id']! as String, nearby.fetchedAt, item);
            }
          }
        }
      } on FormatException {
        // The original is still available offline.
      }
    }
    final cards = await (db.select(
      db.waterbodyCards,
    )..where((row) => row.id.isIn(ids))).get();
    for (final card in cards) {
      if (card.details == null) continue;
      try {
        final json = jsonDecode(card.details!);
        if (json is Map<String, Object?>) accept(card.id, card.fetchedAt, json);
      } on FormatException {
        // The original is still available offline.
      }
    }
    return {for (final entry in found.entries) entry.key: entry.value.names};
  }
}
