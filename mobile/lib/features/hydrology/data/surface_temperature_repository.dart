import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/hydrology/domain/surface_temperature.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

typedef SurfaceTemperaturePoint = ({
  String id,
  double latitude,
  double longitude,
});

String _cacheKey(String id, SurfaceTemperaturePoint? point) => point == null
    ? '${SurfaceTemperatureRepository.prefix}$id'
    : '${SurfaceTemperatureRepository.prefix}river/v1/$id/'
          '${point.latitude.toStringAsFixed(2)}/${point.longitude.toStringAsFixed(2)}';

/// Public environmental cache. The UI and index read only the local database.
class SurfaceTemperatureRepository {
  new(this.db, this.api, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final ApiClient api;
  final DateTime Function() _clock;
  final _inFlight = <String>{};
  final _pending = <String>{};
  final _lastAttempts = <String, DateTime>{};
  static const prefix = 'surface-temperature/';

  Stream<SurfaceTemperature?> watch(
    String id, {
    SurfaceTemperaturePoint? point,
  }) => db
      .customSelect(
        'SELECT value FROM sync_state WHERE "key" = ?',
        variables: [Variable<String>(_cacheKey(id, point))],
        // A favourite may resolve after the first subscription.
        readsFrom: {db.syncState, db.waterbodyCards, db.weatherSnapshots},
      )
      .watch()
      .map((rows) {
        _requestRefresh(id, point);
        return rows.isEmpty ? null : _decode(rows.single.read<String>('value'));
      });

  void _requestRefresh(String id, SurfaceTemperaturePoint? point) {
    unawaited(
      refresh(id, point: point).onError<Object>((_, _) {
        // Keep the local copy; expiry is checked before using it in an index.
      }),
    );
  }

  static SurfaceTemperature _decode(String value) {
    final saved = jsonDecode(value) as Map<String, Object?>;
    return SurfaceTemperature.fromJson(
      saved['data']! as Map<String, Object?>,
      DateTime.parse(saved['fetched_at']! as String),
    );
  }

  /// Resolves the public waterbody location from local facts, without user GPS.
  Future<Map<String, Object?>?> _location(String id) async {
    final card = await (db.select(
      db.waterbodyCards,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (card?.details case final String details) {
      return jsonDecode(details) as Map<String, Object?>;
    }
    final nearby = await (db.select(
      db.weatherSnapshots,
    )..where((r) => r.kind.equals('nearby_waterbodies'))).getSingleOrNull();
    if (nearby == null) return null;
    final saved = jsonDecode(nearby.payload) as Map<String, Object?>;
    for (final item in saved['items'] as List<Object?>? ?? []) {
      if (item is Map<String, Object?> && item['id'] == id) return item;
    }
    return null;
  }

  Future<void> refresh(String id, {SurfaceTemperaturePoint? point}) async {
    final key = _cacheKey(id, point);
    if (!_inFlight.add(key)) {
      _pending.add(key);
      return;
    }
    try {
      final row = await (db.select(
        db.syncState,
      )..where((r) => r.key.equals(key))).getSingleOrNull();
      final now = _clock();
      final attempted = _lastAttempts[key];
      if (attempted != null &&
          attempted.toUtc().toIso8601String().substring(0, 10) ==
              now.toUtc().toIso8601String().substring(0, 10) &&
          now.difference(attempted) < const Duration(hours: 1)) {
        return;
      }
      SurfaceTemperature? saved;
      if (row != null) {
        saved = _decode(row.value);
        if (!saved.needsFreezingMetadata &&
            saved.isCurrent(now) &&
            now.difference(saved.fetchedAt) < const Duration(hours: 1)) {
          return;
        }
      }
      final location = await _location(id);
      final centroid = location?['centroid'];
      final kind = location?['kind'];
      if (centroid is! Map<String, Object?> || kind is! String) return;
      if (!{
        'lake',
        'reservoir',
        'regulated_lake',
        'pond',
        'river',
      }.contains(kind)) {
        return;
      }
      if (point != null && kind != 'river') return;
      final selectedLatitude = point == null
          ? null
          : double.parse(point.latitude.toStringAsFixed(2));
      final selectedLongitude = point == null
          ? null
          : double.parse(point.longitude.toStringAsFixed(2));
      _lastAttempts[key] = now;
      final response = await api.get(
        '/hydrology/water-temperature',
        query: {
          'lat': selectedLatitude ?? centroid['latitude'],
          'lon': selectedLongitude ?? centroid['longitude'],
          'kind': kind,
        },
      );
      final json = Map<String, Object?>.of(
        response['data']! as Map<String, Object?>,
      );
      if (point != null) {
        json['selected_point'] = {
          'latitude': selectedLatitude,
          'longitude': selectedLongitude,
        };
      }
      SurfaceTemperature.fromJson(json, now); // validate before persisting
      if (saved?.valueAt(now) != null &&
          {
            'provider_unavailable',
            'missing_forcing',
          }.contains(json['reason'])) {
        return;
      }
      await db
          .into(db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: key,
              value: jsonEncode({
                'data': json,
                'fetched_at': now.toUtc().toIso8601String(),
              }),
            ),
          );
    } finally {
      _inFlight.remove(key);
      if (_pending.remove(key)) _requestRefresh(id, point);
    }
  }
}

final surfaceTemperatureRepositoryProvider =
    Provider<SurfaceTemperatureRepository>(
      (ref) => SurfaceTemperatureRepository(
        ref.watch(appDatabaseProvider),
        ref.watch(apiClientProvider),
      ),
    );

final StreamProviderFamily<SurfaceTemperature?, String>
surfaceTemperatureProvider = StreamProvider.autoDispose
    .family<SurfaceTemperature?, String>((ref, id) {
      if (ref.watch(favoritesOwnerProvider) == null) return Stream.value(null);
      ref.watch(
        activityClockProvider.select(
          (clock) => clock.value?.toUtc().toIso8601String().substring(0, 13),
        ),
      );
      final repository = ref.watch(surfaceTemperatureRepositoryProvider);
      return repository.watch(id);
    });

final StreamProviderFamily<SurfaceTemperature?, SurfaceTemperaturePoint>
sectionSurfaceTemperatureProvider = StreamProvider.autoDispose
    .family<SurfaceTemperature?, SurfaceTemperaturePoint>((ref, point) {
      if (ref.watch(favoritesOwnerProvider) == null) return Stream.value(null);
      ref.watch(
        activityClockProvider.select(
          (clock) => clock.value?.toUtc().toIso8601String().substring(0, 13),
        ),
      );
      // The cache and request use the same public map point precision.
      final normalized = (
        id: point.id,
        latitude: double.parse(point.latitude.toStringAsFixed(2)),
        longitude: double.parse(point.longitude.toStringAsFixed(2)),
      );
      return ref
          .watch(surfaceTemperatureRepositoryProvider)
          .watch(point.id, point: normalized);
    });
