import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

class LocalFish {
  const new(
    this.scientificName, {
    this.evidence = const [],
    this.personal = false,
  });
  final String scientificName;
  final List<Map<String, Object?>> evidence;
  final bool personal;
}

class WaterbodyFishFacts {
  const new({
    required this.species,
    required this.status,
    required this.at,
    this.truncated = false,
  });
  final List<LocalFish> species;
  final String status;
  final DateTime at;
  final bool truncated;
}

class WaterbodyFishRepository {
  new(this.db, this.api);
  final AppDatabase db;
  final ApiClient api;
  final _inFlight = <String>{};

  Stream<WaterbodyFishFacts?> watch(String id) =>
      (db.select(
        db.waterbodyFishSnapshots,
      )..where((r) => r.waterbodyId.equals(id))).watchSingleOrNull().map((row) {
        if (row == null) return null;
        final json = jsonDecode(row.payload) as Map<String, Object?>;
        return WaterbodyFishFacts(
          status: json['status']! as String,
          at: row.fetchedAt,
          truncated: json['truncated'] as bool? ?? false,
          species: [
            for (final raw in json['species']! as List<Object?>)
              if (raw is Map<String, Object?> &&
                  raw['scientific_name'] is String)
                LocalFish(
                  raw['scientific_name']! as String,
                  evidence: (raw['evidence'] as List<Object?>? ?? [])
                      .cast<Map<String, Object?>>(),
                ),
          ],
        );
      });

  Future<void> refresh(String id, {bool force = false}) async {
    if (!_inFlight.add(id)) return;
    try {
      final row = await (db.select(
        db.waterbodyFishSnapshots,
      )..where((r) => r.waterbodyId.equals(id))).getSingleOrNull();
      final now = DateTime.now().toUtc();
      final unavailable =
          row != null &&
          (jsonDecode(row.payload) as Map<String, Object?>)['status'] ==
              'unavailable';
      if (!force &&
          row != null &&
          now.difference(row.fetchedAt) <
              (unavailable
                  ? const Duration(minutes: 5)
                  : const Duration(days: 7))) {
        return;
      }
      Map<String, Object?> data;
      try {
        final response = await api.get('/waterbodies/$id/fish');
        final raw = response['data'];
        if (raw is! Map<String, Object?>) {
          throw const FormatException('Missing species response data');
        }
        data = raw;
        if (data['waterbody_id'] != id ||
            data['species'] is! List<Object?> ||
            data['status'] is! String) {
          throw const FormatException(
            'Species response does not match its waterbody',
          );
        }
      } on FormatException {
        if (row != null) return;
        data = {
          'status': 'unavailable',
          'species': <Object?>[],
          'reason': 'invalid_response',
        };
      } on AppFailure {
        if (row != null) return;
        data = {
          'status': 'unavailable',
          'species': <Object?>[],
          'reason': 'network',
        };
      }
      await db
          .into(db.waterbodyFishSnapshots)
          .insertOnConflictUpdate(
            WaterbodyFishSnapshotsCompanion.insert(
              waterbodyId: id,
              payload: jsonEncode(data),
              fetchedAt: now,
            ),
          );
    } finally {
      _inFlight.remove(id);
    }
  }
}

final waterbodyFishRepositoryProvider = Provider<WaterbodyFishRepository>(
  (ref) => WaterbodyFishRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
  ),
);
final StreamProviderFamily<WaterbodyFishFacts?, String> waterbodyFishProvider =
    StreamProvider.autoDispose.family<WaterbodyFishFacts?, String>((ref, id) {
      final repository = ref.watch(waterbodyFishRepositoryProvider);
      unawaited(repository.refresh(id));
      return repository.watch(id);
    });
