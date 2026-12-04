// Localized declarative widgets retain readable formatter layout.
// ignore_for_file: lines_longer_than_80_chars
// Nested declarative UI retains formatter indentation.

import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_info_notice.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

class TacklePhotoPicker extends ConsumerStatefulWidget {
  const new({
    required this.selected,
    this.singleSelection = false,
    this.purpose = MediaPurpose.tackle,
    super.key,
  });
  final bool singleSelection;
  final MediaPurpose purpose;
  final List<String> selected;
  @override
  ConsumerState<TacklePhotoPicker> createState() => _TacklePhotoPickerState();
}

class _TacklePhotoPickerState extends ConsumerState<TacklePhotoPicker> {
  late final Set<String> selected = widget.selected.toSet();
  bool busy = false;
  late final MediaOwnerContext initialAccess = ref.read(
    mediaOwnerContextProvider,
  );
  Future<void> action(Future<void> Function() body) async {
    setState(() => busy = true);
    try {
      await body();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).mediaLocalDataError),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final access = ref.watch(mediaOwnerContextProvider);
    final owner =
        access.ownerId == initialAccess.ownerId &&
            access.sessionEpoch == initialAccess.sessionEpoch
        ? access.ownerId
        : null;
    final jobs = owner == null
        ? null
        : ref.watch(mediaUploadsProvider(owner)).asData?.value;
    final intents = owner == null
        ? null
        : ref.watch(tackleMediaIntentsProvider(owner)).asData?.value;
    final excluded = <String>{};
    if (intents != null) {
      for (final intent in intents) {
        if (intent.action == 'delete') {
          excluded.addAll((jsonDecode(intent.photoIds) as List).cast<String>());
        }
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.tacklePhotos)),
      body: owner == null
          ? Center(child: AvailableText(l.noData))
          : ref
                .watch(mediaAssetsProvider(owner))
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(child: Text(l.mediaLocalDataError)),
                  data: (assets) => ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      TackleInfoNotice(l.tacklePhotoPreviewNotice),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          for (final source in ImageSource.values)
                            FilledButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => action(() async {
                                      final id = await ref
                                          .read(mediaRepositoryProvider)
                                          .pickForAttachment(
                                            widget.purpose,
                                            source,
                                          );
                                      if (id != null &&
                                          mounted &&
                                          ref
                                                  .read(
                                                    mediaOwnerContextProvider,
                                                  )
                                                  .sessionEpoch ==
                                              access.sessionEpoch) {
                                        setState(() => selected.add(id));
                                      }
                                    }),
                              icon: Icon(
                                source == ImageSource.camera
                                    ? Icons.camera_alt
                                    : Icons.photo_library,
                              ),
                              label: Text(
                                source == ImageSource.camera
                                    ? l.mediaCamera
                                    : l.mediaGallery,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      for (final asset in assets.where(
                        (asset) =>
                            !asset.remoteDeleted &&
                            !excluded.contains(asset.id),
                      ))
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              children: [
                                if (asset.thumbnail
                                    case final MediaFileManifest thumbnail)
                                  FutureBuilder<File>(
                                    future: ref
                                        .read(mediaRepositoryProvider)
                                        .files
                                        .resolve(thumbnail.path),
                                    builder: (context, snapshot) =>
                                        snapshot.data == null
                                        ? const SizedBox.shrink()
                                        : Image.file(
                                            snapshot.data!,
                                            height: 120,
                                            errorBuilder: (_, _, _) =>
                                                AvailableText(l.noData),
                                          ),
                                  ),
                                CheckboxListTile(
                                  value: selected.contains(asset.id),
                                  onChanged: busy
                                      ? null
                                      : (value) => setState(() {
                                          if (value == true) {
                                            if (widget.singleSelection) {
                                              selected.clear();
                                            }
                                            selected.add(asset.id);
                                          } else {
                                            selected.remove(asset.id);
                                          }
                                        }),
                                  title: Text(
                                    asset.state == MediaAssetState.ready
                                        ? l.tacklePhotoReady
                                        : asset.state == MediaAssetState.failed
                                        ? l.mediaFailed
                                        : l.mediaProcessing,
                                  ),
                                ),
                                if (asset.processed?.targetMet == false ||
                                    asset.thumbnail?.targetMet == false)
                                  Text(l.mediaTargetMissed),
                                if (asset.state == MediaAssetState.failed)
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => action(
                                            () => ref
                                                .read(mediaRepositoryProvider)
                                                .prepare(
                                                  owner,
                                                  asset.id,
                                                  asset.mode,
                                                ),
                                          ),
                                    child: Text(l.mediaRetry),
                                  ),
                                if (asset.processed == null &&
                                    asset.remote != null)
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => action(
                                            () => ref
                                                .read(mediaRepositoryProvider)
                                                .restoreDownload(
                                                  owner,
                                                  asset.id,
                                                ),
                                          ),
                                    child: Text(l.mediaRestore),
                                  ),
                                if (asset.processed != null)
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => action(() async {
                                            final file = await ref
                                                .read(mediaRepositoryProvider)
                                                .files
                                                .resolve(asset.processed!.path);
                                            if (!context.mounted ||
                                                ref
                                                        .read(
                                                          mediaOwnerContextProvider,
                                                        )
                                                        .sessionEpoch !=
                                                    initialAccess
                                                        .sessionEpoch) {
                                              return;
                                            }
                                            await showDialog<void>(
                                              context: context,
                                              builder: (_) =>
                                                  PreparedPhotoPreview(
                                                    file: file,
                                                    owner: owner,
                                                    epoch: initialAccess
                                                        .sessionEpoch,
                                                  ),
                                            );
                                          }),
                                    child: Text(l.tacklePreview),
                                  ),
                                if (asset.processed
                                    case final MediaFileManifest file)
                                  Text(
                                    '${file.width} × ${file.height} · ${file.bytes} B',
                                  ),
                                if (asset.remote == null &&
                                    !asset.remoteDeleted &&
                                    jobs?[asset.id] == null)
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    children: [
                                      for (final mode
                                          in MediaQualityMode.values)
                                        TextButton(
                                          onPressed: busy || asset.mode == mode
                                              ? null
                                              : () => action(
                                                  () => ref
                                                      .read(
                                                        mediaRepositoryProvider,
                                                      )
                                                      .prepare(
                                                        owner,
                                                        asset.id,
                                                        mode,
                                                      ),
                                                ),
                                          child: Text(
                                            mode == MediaQualityMode.normal
                                                ? l.mediaNormal
                                                : l.mediaCompact,
                                          ),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      for (final id in {...widget.selected, ...selected}.where(
                        (id) => !assets.any(
                          (asset) =>
                              asset.id == id &&
                              !asset.remoteDeleted &&
                              !excluded.contains(id),
                        ),
                      ))
                        Card(
                          child: CheckboxListTile(
                            key: ValueKey('tackle-unavailable-photo-$id'),
                            value: selected.contains(id),
                            title: Text(l.tacklePhotoUnavailable),
                            onChanged: busy
                                ? null
                                : (value) => setState(() {
                                    if (value == true) {
                                      if (widget.singleSelection) {
                                        selected.clear();
                                      }
                                      selected.add(id);
                                    } else {
                                      selected.remove(id);
                                    }
                                  }),
                          ),
                        ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: busy
                            ? null
                            : () => Navigator.pop(
                                context,
                                selected
                                    .where((id) => !excluded.contains(id))
                                    .toList(),
                              ),
                        child: Text(l.confirmButton),
                      ),
                    ],
                  ),
                ),
    );
  }
}

class PreparedPhotoPreview extends ConsumerWidget {
  const new({
    required this.file,
    required this.owner,
    required this.epoch,
    super.key,
  });
  final File file;
  final String owner;
  final int epoch;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(mediaOwnerContextProvider);
    if (access.ownerId != owner || access.sessionEpoch != epoch) {
      return const SizedBox.shrink();
    }
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.tacklePhotoReady),
      content: SizedBox(
        width: double.maxFinite,
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: InteractiveViewer(
          child: Image.file(
            file,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => AvailableText(l.noData),
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('prepared-photo-close'),
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}
