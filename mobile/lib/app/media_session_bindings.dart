import 'dart:async';

import 'package:fishtactix/core/auth/serialized_token_store.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/media_guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/core/session/session_media_retention.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/media_coordinator.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_guest_data.dart';
import 'package:fishtactix/features/tackle/data/tackle_recognition_repository.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// Composition only: media never chooses an owner from a route or filename.
final List<Override> mediaSessionOverrides = [
  tokenStoreProvider.overrideWith(
    (ref) => SerializedTokenStore(
      ref.watch(appDatabaseProvider),
      const SecureTokenStore(),
    ),
  ),
  mediaCoordinatorEnabledProvider.overrideWithValue(true),
  tackleRecognitionRecoveryEnabledProvider.overrideWithValue(true),
  fishRecognitionRecoveryEnabledProvider.overrideWithValue(true),
  guestDataHandlersProvider.overrideWith(
    (ref) => [
      ...buildGuestDataHandlers(ref.watch(appDatabaseProvider)),
      TackleGuestData(ref.watch(appDatabaseProvider)),
      MediaGuestData(() => ref.read(mediaRepositoryProvider)),
    ],
  ),
  mediaOwnerContextProvider.overrideWith((ref) {
    final session = ref.watch(sessionControllerProvider);
    final epoch = ref.watch(sessionEpochProvider);
    final ending = epoch.ending;
    if (ending) {
      return MediaOwnerContext(
        ownerId: null,
        cloudAllowed: false,
        sessionEpoch: epoch.value,
      );
    }
    final owner = switch (session) {
      SignedIn(:final account) ||
      AwaitingVerification(:final account) ||
      ConfirmFishingSession(:final account) => account.id,
      Guest() || ConfirmGuestData() => guestUserId,
      _ => null,
    };
    return MediaOwnerContext(
      ownerId: owner,
      cloudAllowed:
          session is SignedIn && session.account.deletionScheduledFor == null,
      sessionEpoch: epoch.value,
    );
  }),
  tackleRepositoryProvider.overrideWith(
    (ref) => TackleRepository(
      ref.watch(appDatabaseProvider),
      isOwner: (owner) => ref.read(mediaOwnerContextProvider).ownerId == owner,
      epoch: () => ref.read(mediaOwnerContextProvider).sessionEpoch,
      onChanged: () => Zone.root.run(() {
        if (ref.mounted && ref.read(mediaOwnerContextProvider).cloudAllowed) {
          ref.read(syncCoordinatorProvider).requestSync();
        }
      }),
    ),
  ),
  sessionMediaRetentionProvider.overrideWith(_MediaRetentionAdapter.new),
];

class _MediaRetentionAdapter implements SessionMediaRetention {
  new(this.ref);
  final Ref ref;
  MediaLifecycle get media => ref.read(mediaRepositoryProvider);
  @override
  Future<bool> hasLocalPhotos(String ownerId) => media.hasLocalPhotos(ownerId);
  @override
  Future<void> retainOwner(String ownerId) => media.retainOwner(ownerId);
  @override
  Future<void> deleteOwner(String ownerId) => media.deleteOwner(ownerId);
  @override
  void invalidateSession() => media.invalidateSession();
}
