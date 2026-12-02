import 'dart:convert';

import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/trips/data/local_trip_store.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_preview.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

class TripPreviewRepository {
  const new(this.store, this.api);
  final LocalTripStore store;
  final ApiClient api;

  Stream<TripPreview?> watch(TripDraft draft) => store
      .watchFacts(draft.ownerId, draft.id, draft.factContextKey)
      .map((row) {
        if (row == null) return null;
        try {
          return TripPreview.fromJson(
            jsonDecode(row.payload) as Map<String, Object?>,
          );
        } on Object {
          return null;
        }
      });

  /// Explicit refresh only. The response is validated then written to SQLite.
  Future<void> refresh(TripDraft draft) async {
    final generation = store.generation;
    final payload = jsonEncode(draft.toJson());
    if (!await store.canRefresh(
      ownerId: draft.ownerId,
      tripId: draft.id,
      expectedDraftPayload: payload,
      requestGeneration: generation,
    )) {
      return;
    }
    Map<String, Object?>? point(bool origin) {
      final place = origin ? draft.origin : draft.destination;
      return place == null
          ? null
          : {
              'latitude': place.point.latitude,
              'longitude': place.point.longitude,
              'timezone': place.timezoneId,
            };
    }

    final response = await api.post(
      '/trips/preview',
      accountId: draft.ownerId == guestUserId ? null : draft.ownerId,
      data: {
        'origin': point(true),
        'destination': point(false),
        'departure_date': draft.departureDate?.iso,
        'planned_travel_seconds': draft.plannedTravelSeconds,
        'stay': draft.stayPeriod?.toJson(),
      },
    );
    late final Map<String, Object?> data;
    late final TripPreview incoming;
    try {
      data = response['data']! as Map<String, Object?>;
      incoming = TripPreview.fromJson(data);
    } on Object {
      throw const ApiFailure(
        status: 502,
        code: 'trip_response_invalid',
        title: 'Invalid trip preview.',
      );
    }
    // A transport-successful response can still represent a transient source
    // failure. Retain the last verified line, with its original source time.
    // Confirmed no-route and known impassability must replace the old result.
    if (incoming.road.status == TripRoadStatus.unavailable &&
        const {
          'source_unavailable',
          'authority_unavailable',
        }.contains(incoming.road.geometryReason)) {
      final cached = await watch(draft).first;
      if (cached?.road.supportsPlanningMap == true &&
          cached?.road.geometry != null) {
        throw const ApiFailure(
          status: 503,
          code: 'trip_route_unavailable',
          title: 'Trip route source is unavailable.',
        );
      }
    }
    await store.saveFacts(
      ownerId: draft.ownerId,
      tripId: draft.id,
      contextKey: draft.factContextKey,
      requestGeneration: generation,
      expectedDraftPayload: payload,
      payload: data,
      fetchedAt: DateTime.now().toUtc(),
    );
  }
}

final tripPreviewRepositoryProvider = Provider<TripPreviewRepository>(
  (ref) => TripPreviewRepository(
    ref.watch(localTripStoreProvider),
    ref.watch(apiClientProvider),
  ),
);
final StreamProviderFamily<TripPreview?, TripDraft> tripPreviewProvider =
    StreamProvider.autoDispose.family<TripPreview?, TripDraft>(
      (ref, draft) => ref.watch(tripPreviewRepositoryProvider).watch(draft),
    );
