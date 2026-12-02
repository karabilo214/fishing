import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/trips/data/local_trip_store.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

class TripPlaceResults {
  const new({required this.places, required this.fetchedAt});
  final List<TripPlace> places;
  final DateTime fetchedAt;
}

/// Search results and resolved points are persisted before UI reads.
class TripPlacesRepository {
  const new(this.store, this.api);
  final LocalTripStore store;
  final ApiClient api;

  String _key(String operation, Object query, String language) =>
      'trip-places/v1:$operation:${sha256.convert(utf8.encode(jsonEncode([query, language])))}';

  Stream<TripPlaceResults?> _watch(TripDraft draft, String key) =>
      store.watchFacts(draft.ownerId, draft.id, key).map((row) {
        if (row == null) return null;
        try {
          final json = jsonDecode(row.payload) as Map<String, Object?>;
          if (json['schema_version'] != 'trip-places/v1') return null;
          return TripPlaceResults(
            places: _places(json),
            fetchedAt: row.fetchedAt.toUtc(),
          );
        } on Object {
          return null;
        }
      });

  Stream<TripPlaceResults?> watchSearch(
    TripDraft draft,
    String query,
    String language,
  ) => _watch(draft, _key('search', query.trim(), language));

  Future<void> search(TripDraft draft, String query, String language) async {
    final text = query.trim();
    if (text.isEmpty) return;
    await _fetch(draft, 'search', {
      'text': text,
      'language': language,
    }, _key('search', text, language));
  }

  Future<TripPlace?> resolveMapPoint(
    TripDraft draft,
    TripGeoPoint point,
    String language,
  ) async {
    final key = _key('resolve', point.toJson(), language);
    final saved = await _fetch(
      draft,
      'resolve',
      {...point.toJson(), 'language': language},
      key,
      expectedPoint: point,
    );
    if (!saved) return null;
    final observation = await _watch(draft, key).first;
    return observation?.places.firstOrNull;
  }

  Future<bool> _fetch(
    TripDraft draft,
    String operation,
    Map<String, Object?> request,
    String key, {
    TripGeoPoint? expectedPoint,
  }) async {
    final generation = store.generation;
    final current = await TripsRepository(store)
        .watch(draft.ownerId, draft.id)
        .first;
    if (current == null || generation != store.generation) return false;
    final expected = jsonEncode(current.toJson());
    if (!await store.canRefresh(
      ownerId: draft.ownerId,
      tripId: draft.id,
      expectedDraftPayload: expected,
      requestGeneration: generation,
    )) {
      return false;
    }
    final response = await api.post(
      '/trips/places/$operation',
      data: request,
      accountId: draft.ownerId == guestUserId ? null : draft.ownerId,
    );
    late final List<TripPlace> places;
    try {
      places = _places(response['data']! as Map<String, Object?>);
      if (expectedPoint != null &&
          (places.length > 1 || places.any((p) => p.point != expectedPoint))) {
        throw const FormatException();
      }
      final expectedSelection = expectedPoint == null
          ? TripPlaceSelection.search
          : TripPlaceSelection.map;
      if (places.any(
        (p) =>
            p.selection != expectedSelection ||
            p.sourceId == null ||
            p.attribution == null,
      )) {
        throw const FormatException();
      }
    } on Object {
      throw const ApiFailure(
        status: 502,
        code: 'trip_places_response_invalid',
        title: 'Invalid trip places response.',
      );
    }
    return await store.saveFacts(
      ownerId: draft.ownerId,
      tripId: draft.id,
      contextKey: key,
      requestGeneration: generation,
      expectedDraftPayload: expected,
      payload: {
        'schema_version': 'trip-places/v1',
        'places': [for (final p in places) p.toJson()],
      },
      fetchedAt: DateTime.now().toUtc(),
    );
  }

  static List<TripPlace> _places(Map<String, Object?> json) =>
      List.unmodifiable([
        for (final place in json['places']! as List<Object?>)
          TripPlace.fromJson(place! as Map<String, Object?>),
      ]);
}

final tripPlacesRepositoryProvider = Provider<TripPlacesRepository>(
  (ref) => TripPlacesRepository(
    ref.watch(localTripStoreProvider),
    ref.watch(apiClientProvider),
  ),
);
final StreamProviderFamily<
  TripPlaceResults?,
  ({TripDraft draft, String query, String language})
>
tripPlaceSearchProvider = StreamProvider.autoDispose
    .family<
      TripPlaceResults?,
      ({TripDraft draft, String query, String language})
    >(
      (ref, key) => ref
          .watch(tripPlacesRepositoryProvider)
          .watchSearch(key.draft, key.query, key.language),
    );
