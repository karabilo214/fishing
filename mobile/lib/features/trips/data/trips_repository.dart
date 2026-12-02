import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/features/trips/data/local_trip_store.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// The same account/guest boundary is used for every private trip observation.
final tripOwnerProvider = Provider<String?>(
  (ref) => switch (ref.watch(sessionControllerProvider)) {
    SignedIn(:final account) => account.id,
    Guest() => guestUserId,
    _ => null,
  },
);

final localTripStoreProvider = Provider<LocalTripStore>((ref) {
  final store = LocalTripStore(
    ref.watch(appDatabaseProvider),
    isOwner: (id) => ref.read(tripOwnerProvider) == id,
  );
  ref
    ..listen(tripOwnerProvider, (previous, next) {
      if (previous != next) store.invalidateSession();
    })
    ..onDispose(store.invalidateSession);
  return store;
});

class TripsRepository {
  const new(this.store, {this.onChanged});
  final LocalTripStore store;
  final void Function()? onChanged;

  Stream<List<TripDraft>> watchAll(String ownerId) => store
      .watchDrafts(ownerId)
      .map(
        (rows) => [
          for (final row in rows)
            if (_decode(row) case final TripDraft draft) draft,
        ],
      );

  Stream<TripDraft?> watch(String ownerId, String id) => store
      .watchDraft(ownerId, id)
      .map((row) => row == null ? null : _decode(row));

  Future<bool> save(TripDraft draft) async {
    final saved = await store.saveDraft(
      ownerId: draft.ownerId,
      id: draft.id,
      payload: draft.toJson(),
      updatedAt: draft.updatedAt,
    );
    if (saved && draft.ownerId != guestUserId) onChanged?.call();
    return saved;
  }

  Future<bool> update(
    String ownerId,
    String id,
    TripDraft? Function(TripDraft) change,
  ) async {
    final saved = await store.updateDraft(ownerId, id, change);
    if (saved && ownerId != guestUserId) onChanged?.call();
    return saved;
  }

  Future<void> delete(String ownerId, String id) async {
    await store.deleteDraft(ownerId, id);
    if (ownerId != guestUserId) onChanged?.call();
  }

  static TripDraft? _decode(TripDraftRow row) {
    try {
      final draft = TripDraft.fromJson(
        jsonDecode(row.payload) as Map<String, Object?>,
      );
      return draft.ownerId == row.ownerId && draft.id == row.id ? draft : null;
    } on Object {
      // A corrupt private draft is never sent to telemetry or another owner.
      return null;
    }
  }
}

final tripsRepositoryProvider = Provider<TripsRepository>(
  (ref) => TripsRepository(
    ref.watch(localTripStoreProvider),
    onChanged: () => ref.read(syncCoordinatorProvider).requestSync(),
  ),
);
final StreamProviderFamily<List<TripDraft>, String> tripDraftsProvider =
    StreamProvider.autoDispose.family<List<TripDraft>, String>(
      (ref, ownerId) => ref.watch(tripsRepositoryProvider).watchAll(ownerId),
    );
final StreamProviderFamily<TripDraft?, ({String ownerId, String id})>
tripDraftProvider = StreamProvider.autoDispose
    .family<TripDraft?, ({String ownerId, String id})>(
      (ref, key) =>
          ref.watch(tripsRepositoryProvider).watch(key.ownerId, key.id),
    );
