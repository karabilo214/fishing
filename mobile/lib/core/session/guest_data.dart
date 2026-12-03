import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/activity_guest_data.dart';
import 'package:fishtactix/features/favorites/data/favorites_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/profile/data/preferences_guest_data.dart';
import 'package:fishtactix/features/trips/data/trips_guest_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Local owner id of records created without an account (guest mode).
///
/// Registration is optional (roadmap 1.6.11): a guest uses everything that
/// works on the phone; nothing is synchronised. When the guest signs in, the
/// app asks whether to move this data into the account; otherwise it is
/// deleted and the account starts from a clean slate.
const guestUserId = 'guest';

/// One kind of guest data (units, later tackle, sessions, catches...).
abstract interface class GuestDataHandler {
  /// Creates what a guest needs to start (e.g. default settings).
  Future<void> prepare();

  /// Whether the guest created or changed something worth keeping.
  Future<bool> hasData();

  /// Re-owns the data by [userId] and queues it for synchronisation.
  Future<void> transferTo(String userId);

  /// Deletes the guest data.
  Future<void> discard();
}

/// The single place listing guest data; new features add their handler here.
final guestDataHandlersProvider = Provider<List<GuestDataHandler>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return buildGuestDataHandlers(db);
});

List<GuestDataHandler> buildGuestDataHandlers(AppDatabase db) => [
  PreferencesGuestData(db),
  FavoritesGuestData(db),
  ActivityGuestData(db),
  TripsGuestData(db),
  FishingSessionsGuestData(db),
];
