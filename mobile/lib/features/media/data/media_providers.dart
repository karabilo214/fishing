import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/media/data/local_media_references.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_processor.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// The session integration overrides this; the standalone feature fails closed.
final mediaOwnerContextProvider = Provider<MediaOwnerContext>(
  (ref) => const MediaOwnerContext.none(),
);
final mediaRepositoryProvider = Provider<MediaRepository>((ref) {
  final repository = MediaRepository(
    vault: ref.watch(mediaVaultProvider),
    api: ref.watch(apiClientProvider),
    context: () => ref.read(mediaOwnerContextProvider),
    files: MediaFiles(),
    processor: const AndroidMediaProcessor(),
    picker: ImagePicker(),
    deletionGuard: ref.watch(localMediaReferencesProvider),
  );
  ref.listen(mediaOwnerContextProvider, (previous, next) {
    if (previous?.ownerId != next.ownerId ||
        previous?.cloudAllowed != next.cloudAllowed ||
        previous?.sessionEpoch != next.sessionEpoch) {
      repository.invalidateSession();
    }
  });
  // Listener registration and disposal are separate lifecycle operations.
  // ignore: cascade_invocations
  ref.onDispose(repository.dispose);
  return repository;
});

// Public family type is inferred from its explicit generic arguments.
// ignore: specify_nonobvious_property_types
final mediaAssetsProvider = StreamProvider.autoDispose
    .family<List<MediaAsset>, String>(
      (ref, owner) => ref.watch(mediaRepositoryProvider).watchAll(owner),
    );
// See the explicit family arguments.
// ignore: specify_nonobvious_property_types
final mediaUploadsProvider = StreamProvider.autoDispose
    .family<Map<String, Map<String, Object?>>, String>(
      (ref, owner) => ref.watch(mediaRepositoryProvider).watchUploads(owner),
    );

// See the explicit family arguments.
// ignore: specify_nonobvious_property_types
final mediaKeepOriginalProvider = StreamProvider.autoDispose
    .family<bool, String>(
      (ref, owner) =>
          ref.watch(mediaRepositoryProvider).watchKeepOriginal(owner),
    );
