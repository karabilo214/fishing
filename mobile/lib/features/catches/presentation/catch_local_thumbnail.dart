import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// A verified local thumbnail. Originals and network downloads are never used.
class CatchLocalThumbnail extends ConsumerStatefulWidget {
  const new({
    required this.owner,
    required this.photoIds,
    required this.bindings,
    this.size = 64,
    super.key,
  });
  final String owner;
  final List<String> photoIds;
  final List<CatchPhotoBinding> bindings;
  final double size;
  @override
  ConsumerState<CatchLocalThumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends ConsumerState<CatchLocalThumbnail> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);
  String? signature;
  Future<File?>? file;
  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == widget.owner &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;

  bool eligible(MediaAsset asset) {
    final binding = widget.bindings
        .where((value) => value.mediaId == asset.id)
        .firstOrNull;
    if (binding == null ||
        asset.ownerId != widget.owner ||
        asset.remoteDeleted ||
        asset.state != MediaAssetState.ready ||
        asset.thumbnail == null ||
        asset.processed?.sha256 != binding.localProcessedSha256) {
      return false;
    }
    final canonical = binding.canonicalSourceSha256;
    if (canonical == null) return true;
    final variants = asset.remote?['variants'];
    return variants is List<Object?> &&
        variants.any(
          (value) =>
              value is Map<String, Object?> &&
              value['variant'] == 'processed' &&
              value['sha256'] == canonical,
        );
  }

  Future<File?> load(
    MediaRepository repository,
    List<MediaAsset> assets,
    String captured,
  ) async {
    for (final asset in assets) {
      try {
        final thumbnail = asset.thumbnail!;
        final local = await repository.files.resolve(thumbnail.path);
        if (!current || signature != captured) return null;
        if (!local.existsSync() || local.lengthSync() != thumbnail.bytes) {
          continue;
        }
        final hash = (await sha256.bind(local.openRead()).first).toString();
        if (!current || signature != captured) return null;
        if (hash == thumbnail.sha256) return local;
      } on Object {
        // Missing/corrupt private bytes remain unavailable; no download fallback.
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mediaOwnerContextProvider);
    if (!current || widget.photoIds.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final assets =
        ref.watch(mediaAssetsProvider(widget.owner)).value ??
        const <MediaAsset>[];
    final candidates = <MediaAsset>[
      for (final id in widget.photoIds)
        if (assets
                .where((asset) => asset.id == id && eligible(asset))
                .firstOrNull
            case final MediaAsset asset)
          asset,
    ];
    final next = jsonEncode([
      widget.owner,
      access.sessionEpoch,
      for (final asset in candidates)
        [asset.id, asset.processed!.sha256, asset.thumbnail!.toJson()],
    ]);
    if (next != signature) {
      signature = next;
      file = candidates.isEmpty
          ? Future.value()
          : load(ref.read(mediaRepositoryProvider), candidates, next);
    }
    final unavailable = Tooltip(
      message: l.tacklePhotoUnavailable,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, size: 24),
            Text(
              l.tacklePhotoUnavailable,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
    return SizedBox.square(
      dimension: widget.size,
      child: FutureBuilder<File?>(
        key: ValueKey(next),
        future: file,
        builder: (context, saved) {
          if (!current || signature != next || saved.data == null) {
            return unavailable;
          }
          return Image.file(
            saved.data!,
            key: ValueKey('catch-thumbnail-${saved.data!.path.hashCode}'),
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => unavailable,
          );
        },
      ),
    );
  }
}
