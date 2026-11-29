import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// Local-only, reactive settings for presentation. Null means that settings
/// are not available yet; another account's units are never used as a fallback.
final displayUnitsProvider = Provider<AsyncValue<DisplayUnits?>>((ref) {
  final userId = switch (ref.watch(sessionControllerProvider)) {
    SignedIn(:final account) => account.id,
    Guest() => guestUserId,
    _ => null,
  };
  if (userId == null) {
    return const AsyncData(null);
  }
  return ref.watch(_unitsForUserProvider(userId));
});

final StreamProviderFamily<DisplayUnits?, String> _unitsForUserProvider =
    StreamProvider.autoDispose.family<DisplayUnits?, String>((ref, userId) {
      final db = ref.watch(appDatabaseProvider);
      return (db.select(db.preferences)..where((p) => p.userId.equals(userId)))
          .watchSingleOrNull()
          .map((row) => row == null ? null : DisplayUnits.fromPreference(row));
    });
