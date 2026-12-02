// Nested declarative widgets retain formatter indentation.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:async';
import 'dart:io';

import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

class MediaScreen extends ConsumerStatefulWidget {
  const new({this.initialPurpose, super.key});
  final MediaPurpose? initialPurpose;
  @override
  ConsumerState<MediaScreen> createState() => _MediaScreenState();
}

class _MediaScreenState extends ConsumerState<MediaScreen> {
  MediaPurpose? _purpose;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _purpose = widget.initialPurpose;
    unawaited(_recover());
  }

  Future<void> _recover() async {
    try {
      await ref.read(mediaRepositoryProvider).recoverPicker();
      final owner = ref.read(mediaOwnerContextProvider).ownerId;
      if (owner != null) {
        await ref.read(mediaRepositoryProvider).recoverLocalProcessing(owner);
      }
    } on Object {
      /* A recovered result remains private and retryable. */
    }
  }

  Future<void> _action(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).mediaLocalDataError),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final access = ref.watch(mediaOwnerContextProvider);
    final owner = access.ownerId;
    String purpose(MediaPurpose value) => switch (value) {
      MediaPurpose.fish => l.mediaFish,
      MediaPurpose.waterbody => l.mediaWaterbody,
      MediaPurpose.tackle => l.mediaTackle,
      MediaPurpose.gallery => l.mediaGeneral,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l.mediaTitle)),
      body: owner == null
          ? Center(child: Text(l.mediaCloudAccount))
          : ref
                .watch(mediaAssetsProvider(owner))
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(child: Text(l.mediaLocalDataError)),
                  data: (assets) {
                    final jobs =
                        ref.watch(mediaUploadsProvider(owner)).asData?.value ??
                        {};
                    final keep = ref
                        .watch(mediaKeepOriginalProvider(owner))
                        .asData
                        ?.value;
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        DropdownButtonFormField<MediaPurpose>(
                          initialValue: _purpose,
                          decoration: InputDecoration(
                            labelText: l.mediaPurpose,
                          ),
                          items: [
                            for (final value in MediaPurpose.values)
                              DropdownMenuItem(
                                value: value,
                                child: Text(purpose(value)),
                              ),
                          ],
                          onChanged: _busy
                              ? null
                              : (value) => setState(() => _purpose = value),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: _busy || _purpose == null
                                  ? null
                                  : () => _action(
                                      () => ref
                                          .read(mediaRepositoryProvider)
                                          .pick(_purpose!, ImageSource.camera),
                                    ),
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: Text(l.mediaCamera),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busy || _purpose == null
                                  ? null
                                  : () => _action(
                                      () => ref
                                          .read(mediaRepositoryProvider)
                                          .pick(_purpose!, ImageSource.gallery),
                                    ),
                              icon: const Icon(Icons.photo_library_outlined),
                              label: Text(l.mediaGallery),
                            ),
                          ],
                        ),
                        if (_busy) const LinearProgressIndicator(),
                        if (keep != null)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: keep,
                            onChanged: _busy
                                ? null
                                : (value) => _action(
                                    () => ref
                                        .read(mediaRepositoryProvider)
                                        .setKeepOriginal(owner, value),
                                  ),
                            title: Text(l.mediaKeepOriginal),
                          ),
                        Text(l.mediaOriginalNotice),
                        const SizedBox(height: 12),
                        if (assets.isEmpty) Text(l.mediaEmpty),
                        for (final asset in assets)
                          Card(
                            key: ValueKey((owner, asset.id)),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    purpose(asset.purpose),
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                  if (asset.remoteDeleted)
                                    Text(l.mediaRemoteDeleted),
                                  if (asset.remote != null &&
                                      asset.processed == null) ...[
                                    Text(l.mediaCloudOnly),
                                    if (access.cloudAllowed)
                                      OutlinedButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _action(
                                                () => ref
                                                    .read(
                                                      mediaRepositoryProvider,
                                                    )
                                                    .restoreDownload(
                                                      owner,
                                                      asset.id,
                                                    ),
                                              ),
                                        child: Text(l.mediaRestore),
                                      ),
                                  ],
                                  if (asset.thumbnail != null)
                                    FutureBuilder<File>(
                                      future: ref
                                          .read(mediaRepositoryProvider)
                                          .files
                                          .resolve(asset.thumbnail!.path),
                                      builder: (context, snapshot) =>
                                          snapshot.data == null
                                          ? const SizedBox(height: 160)
                                          : GestureDetector(
                                              onTap: () => _preview(asset),
                                              child: Image.file(
                                                snapshot.data!,
                                                height: 180,
                                                fit: BoxFit.contain,
                                                errorBuilder: (_, _, _) =>
                                                    Text(l.mediaLocalDataError),
                                              ),
                                            ),
                                    ),
                                  if (asset.state ==
                                          MediaAssetState.importing ||
                                      asset.state == MediaAssetState.processing)
                                    Text(l.mediaProcessing),
                                  if (asset.state ==
                                      MediaAssetState.failed) ...[
                                    Text(l.mediaFailed),
                                    TextButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _action(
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
                                  ],
                                  if (asset.processed
                                      case final MediaFileManifest file) ...[
                                    Text(
                                      '${file.width} × ${file.height} · '
                                      '${file.bytes} B · ${file.mime}',
                                    ),
                                    Text(l.mediaPreviewNotice),
                                    if (!file.targetMet ||
                                        asset.thumbnail?.targetMet == false)
                                      Text(l.mediaTargetMissed),
                                    if (access.cloudAllowed &&
                                        asset.remote != null)
                                      TextButton.icon(
                                        onPressed: _busy
                                            ? null
                                            : () => _delete(asset, true),
                                        icon: const Icon(
                                          Icons.delete_forever_outlined,
                                        ),
                                        label: Text(l.mediaDeleteBoth),
                                      ),
                                    if (asset.processed != null ||
                                        asset.originalPath != null)
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _delete(asset, false),
                                        child: Text(l.mediaDeleteLocal),
                                      ),
                                    if (jobs[asset.id] == null)
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          for (final mode
                                              in MediaQualityMode.values)
                                            OutlinedButton(
                                              onPressed:
                                                  _busy || asset.mode == mode
                                                  ? null
                                                  : () => _action(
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
                                    if (access.cloudAllowed &&
                                        jobs[asset.id] == null)
                                      FilledButton(
                                        onPressed:
                                            _busy ||
                                                asset.state !=
                                                    MediaAssetState.ready
                                            ? null
                                            : () => _action(
                                                () => ref
                                                    .read(
                                                      mediaRepositoryProvider,
                                                    )
                                                    .enqueueUpload(
                                                      owner,
                                                      asset.id,
                                                    ),
                                              ),
                                        child: Text(l.mediaUpload),
                                      ),
                                    if (!access.cloudAllowed)
                                      Text(l.mediaCloudAccount),
                                  ],
                                  if (jobs[asset.id]
                                      case final Map<String, Object?> job) ...[
                                    Text(switch (job['state']) {
                                      'pending' => l.mediaPending,
                                      'processing' => l.mediaUploading,
                                      'retry' => l.mediaRetryQueued,
                                      'conflict' => l.mediaConflict,
                                      'failed' => l.mediaUploadFailed,
                                      'synced' => l.mediaSynced,
                                      'delete_pending' => l.mediaDeletePending,
                                      _ => l.mediaPaused,
                                    }),
                                    if (job['state'] == 'processing')
                                      if (job['total_bytes']
                                          case final int total when total > 0)
                                        LinearProgressIndicator(
                                          value:
                                              (job['sent_bytes'] as int? ?? 0) /
                                              total,
                                        ),
                                    if (access.cloudAllowed &&
                                        const [
                                          'retry',
                                          'failed',
                                          'paused',
                                        ].contains(job['state']))
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _action(
                                                () => ref
                                                    .read(
                                                      mediaRepositoryProvider,
                                                    )
                                                    .retryUpload(
                                                      owner,
                                                      asset.id,
                                                    ),
                                              ),
                                        child: Text(l.mediaRetry),
                                      ),
                                    if (const [
                                      'pending',
                                      'processing',
                                      'retry',
                                    ].contains(job['state']))
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => ref
                                                  .read(mediaRepositoryProvider)
                                                  .cancelUpload(
                                                    owner,
                                                    asset.id,
                                                  ),
                                        child: Text(l.mediaPause),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
    );
  }

  Future<void> _delete(MediaAsset asset, bool cloud) async {
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(cloud ? l.mediaDeleteBoth : l.mediaDeleteLocal),
        content: Text(
          cloud ? l.mediaDeleteBothNotice : l.mediaDeleteLocalNotice,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.confirmButton),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _action(
      () => cloud
          ? ref
                .read(mediaRepositoryProvider)
                .deleteCloudPhoto(asset.ownerId, asset.id)
          : ref
                .read(mediaRepositoryProvider)
                .deleteLocalPhoto(asset.ownerId, asset.id),
    );
  }

  Future<void> _preview(MediaAsset asset) async {
    final manifest = asset.processed;
    if (manifest == null) return;
    final file = await ref
        .read(mediaRepositoryProvider)
        .files
        .resolve(manifest.path);
    if (!mounted) return;
    final epoch = ref.read(mediaOwnerContextProvider).sessionEpoch;
    await showDialog<void>(
      context: context,
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final access = ref.watch(mediaOwnerContextProvider);
          return Dialog(
            child:
                access.ownerId != asset.ownerId || access.sessionEpoch != epoch
                ? Text(AppLocalizations.of(context).mediaCloudAccount)
                : InteractiveViewer(
                    child: Image.file(
                      file,
                      errorBuilder: (_, _, _) => Text(
                        AppLocalizations.of(context).mediaLocalDataError,
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }
}
