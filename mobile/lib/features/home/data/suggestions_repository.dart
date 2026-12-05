import 'dart:convert';
import 'dart:typed_data';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/network/public_http_client.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/map/data/cached_waterbody_names.dart';
import 'package:fishtactix/features/map/domain/waterbody_names.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// Waterbodies for the home screen (Offline First: the screen reads only
/// the local copy). The nearest ones are kept with the weather snapshot of
/// the same grid point, so they go away with it on sign-out.
class SuggestionsRepository {
  const new(this._db, this._api, this._publicHttp, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final ApiClient _api;
  final PublicHttpClient _publicHttp;
  final DateTime Function() _clock;

  static const kind = 'nearby_waterbodies';
  static const refreshAfter = Duration(days: 1);
  static const radiusM = 25000;
  static const candidateLimit = 30;

  /// Fetches the nearest waterbodies when the point moved or the copy is
  /// older than a day. Throws an `AppFailure` and keeps the old copy.
  Future<void> refresh(GridPoint point, {bool force = false}) async {
    final row = await (_db.select(
      _db.weatherSnapshots,
    )..where((s) => s.kind.equals(kind))).getSingleOrNull();
    final now = _clock();
    if (!force &&
        row != null &&
        GridPoint(row.latitude, row.longitude) == point &&
        now.difference(row.fetchedAt) < refreshAfter &&
        _isCurrentSnapshot(row.payload)) {
      return;
    }
    final response = await _api.get(
      '/waterbodies/nearby',
      query: {
        'lat': point.latitude,
        'lon': point.longitude,
        'radius_m': radiusM,
        'limit': candidateLimit,
      },
    );
    final data = response['data'];
    final items = [
      if (data is List<Object?>)
        for (final item in data)
          if (item is Map<String, Object?>)
            // Outlines are not needed for the list and can be large.
            {...item}..remove('geometry'),
    ];
    // Validate the additive names/provenance before replacing the offline copy.
    for (final item in items) {
      SuggestedWaterbody.fromJson(item);
    }
    await _db
        .into(_db.weatherSnapshots)
        .insertOnConflictUpdate(
          WeatherSnapshotsCompanion.insert(
            kind: kind,
            latitude: point.latitude,
            longitude: point.longitude,
            payload: jsonEncode({'limit': candidateLimit, 'items': items}),
            fetchedAt: now,
          ),
        );
    await _cacheImages(items, now);
  }

  static bool _isCurrentSnapshot(String payload) {
    try {
      final json = jsonDecode(payload) as Map<String, Object?>;
      if (json['limit'] != candidateLimit) return false;
      final items = json['items']! as List<Object?>;
      return items.every(
        (item) =>
            item is Map<String, Object?> &&
            WaterbodyNames.fromJson(item).projected,
      );
    } on Object {
      return false;
    }
  }

  /// Keeps the pictures of the current list on the phone (best effort: a
  /// picture that fails now is fetched on the next refresh) and drops the
  /// others.
  Future<void> _cacheImages(
    List<Map<String, Object?>> items,
    DateTime now,
  ) async {
    final urls = {
      for (final item in items)
        if (WaterbodyImage.fromJson(item['image']) case final image?) image.url,
    };
    await (_db.delete(
      _db.cachedImages,
    )..where((c) => c.url.isNotIn(urls))).go();
    final cached = {
      for (final row in await _db.select(_db.cachedImages).get()) row.url,
    };
    for (final url in urls.difference(cached)) {
      try {
        final bytes = await _publicHttp.getBytes(url);
        if (bytes.isEmpty) {
          continue;
        }
        await _db
            .into(_db.cachedImages)
            .insertOnConflictUpdate(
              CachedImagesCompanion.insert(
                url: url,
                bytes: Uint8List.fromList(bytes),
                fetchedAt: now,
              ),
            );
      } on AppFailure {
        // Offline or not found: the card shows the silhouette meanwhile.
      }
    }
  }

  /// The cached picture for [url], updated when it arrives.
  Stream<Uint8List?> watchImage(String url) =>
      (_db.select(_db.cachedImages)..where((c) => c.url.equals(url)))
          .watchSingleOrNull()
          .map((row) => row?.bytes);

  /// Favourites of [ownerId] first, then the nearest waterbodies.
  Stream<List<SuggestedWaterbody>> watch(String? ownerId) => _db
      .customSelect(
        'SELECT 1 AS suggested_waterbody_names_changed',
        readsFrom: {
          _db.weatherSnapshots,
          _db.favoriteWaterbodies,
          _db.waterbodyCards,
        },
      )
      .watch()
      .asyncMap((_) => _load(ownerId));

  Future<List<SuggestedWaterbody>> _load(String? ownerId) async {
    final row = await (_db.select(
      _db.weatherSnapshots,
    )..where((s) => s.kind.equals(kind))).getSingleOrNull();
    final nearby = <SuggestedWaterbody>[];
    if (row != null) {
      final items = (jsonDecode(row.payload) as Map<String, Object?>)['items'];
      if (items is List<Object?>) {
        for (final item in items) {
          if (item is Map<String, Object?>) {
            nearby.add(SuggestedWaterbody.fromJson(item));
          }
        }
      }
    }
    final favorites = ownerId == null
        ? const <FavoriteWaterbodyRow>[]
        : await (_db.select(
            _db.favoriteWaterbodies,
          )..where((f) => f.userId.equals(ownerId))).get();
    final names = await CachedWaterbodyNames(_db)
        .read(favorites.map((favorite) => favorite.waterbodyId));
    return suggest(
      nearby: nearby,
      favorites: [
        for (final f in favorites)
          SuggestedWaterbody(
            id: f.waterbodyId,
            name: f.name,
            names: names[f.waterbodyId] ?? const WaterbodyNames(),
            kind: null,
            areaM2: null,
            latitude: f.latitude,
            longitude: f.longitude,
            distanceM: null,
            favorite: true,
          ),
      ],
      from: row == null ? null : (row.latitude, row.longitude),
      limit: candidateLimit,
    );
  }
}

final suggestionsRepositoryProvider = Provider<SuggestionsRepository>(
  (ref) => SuggestionsRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
    ref.watch(publicHttpClientProvider),
  ),
);

final suggestionsProvider = StreamProvider<List<SuggestedWaterbody>>(
  (ref) => ref
      .watch(suggestionsRepositoryProvider)
      .watch(ref.watch(favoritesOwnerProvider)),
);

// Null while the picture is not cached yet.
final StreamProviderFamily<Uint8List?, String> cachedImageProvider =
    StreamProvider.family<Uint8List?, String>(
      (ref, url) => ref.watch(suggestionsRepositoryProvider).watchImage(url),
    );
