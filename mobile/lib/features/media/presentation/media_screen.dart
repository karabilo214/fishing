// Localized declarative widgets retain readable formatter layout.
// Nested declarative widgets retain formatter indentation.

import 'dart:async';
import 'dart:io';

import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/core/widgets/information_notice.dart';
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
                          isExpanded: true,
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
                            title: ExplanationLabel(
                              label: l.mediaKeepOriginal,
                              message: l.mediaOriginalNotice,
                            ),
                          ),
                        const SizedBox(height: 12),
                        if (assets.isEmpty)
                          InformationNotice(
                            text: l.mediaEmpty,
                            accent: Theme.of(context)
                                .colorScheme
                                .secondaryContainer,
                          ),
                        for (final type in MediaPurpose.values)
                          if (assets.any((asset) => asset.purpose == type))
                            _PhotoCarousel(
                              key: ValueKey((owner, access.sessionEpoch, type)),
                              title: purpose(type),
                              assets: assets
                                  .where((asset) => asset.purpose == type)
                                  .toList(),
                              itemBuilder: (asset) =>
                                  _photoCard(asset, jobs, access),
                            ),
                      ],
                    );
                  },
                ),
    );
  }

  Widget _photoCard(
    MediaAsset asset,
    Map<String, Map<String, Object?>> jobs,
    MediaOwnerContext access,
  ) {
    final owner = access.ownerId!;
    final l = AppLocalizations.of(context);
    return Card(
      key: ValueKey((access.sessionEpoch, owner, asset.id)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (asset.remoteDeleted) Text(l.mediaRemoteDeleted),
            if (asset.remote != null && asset.processed == null) ...[
              Text(l.mediaCloudOnly),
              if (access.cloudAllowed)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _action(
                          () => ref
                              .read(mediaRepositoryProvider)
                              .restoreDownload(owner, asset.id),
                        ),
                  child: Text(l.mediaRestore),
                ),
            ],
            Stack(
              children: [
                SizedBox(
                  width: double.infinity,
                  height: 180,
                  child: asset.thumbnail == null
                      ? const SizedBox.shrink()
                      : FutureBuilder<File>(
                          future: ref
                              .read(mediaRepositoryProvider)
                              .files
                              .resolve(asset.thumbnail!.path),
                          builder: (context, snapshot) => snapshot.data == null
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
                ),
                if (asset.processed != null || asset.originalPath != null)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: IconButton.filledTonal(
                      tooltip: l.mediaDeleteLocal,
                      onPressed: _busy ? null : () => _delete(asset, false),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
              ],
            ),
            if (asset.state == MediaAssetState.importing ||
                asset.state == MediaAssetState.processing)
              Text(l.mediaProcessing),
            if (asset.state == MediaAssetState.failed) ...[
              Text(l.mediaFailed),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _action(
                        () => ref
                            .read(mediaRepositoryProvider)
                            .prepare(owner, asset.id, asset.mode),
                      ),
                child: Text(l.mediaRetry),
              ),
            ],
            if (asset.processed case final MediaFileManifest file) ...[
              Text(
                '${file.width} × ${file.height} · '
                '${file.bytes} B · ${file.mime}',
              ),
              Align(
                alignment: Alignment.centerRight,
                child: ExplanationButton(
                  title: l.mediaTitle,
                  message: l.mediaPreviewNotice,
                ),
              ),
              if (!file.targetMet || asset.thumbnail?.targetMet == false)
                Text(l.mediaTargetMissed),
              if (access.cloudAllowed && asset.remote != null)
                TextButton.icon(
                  onPressed: _busy ? null : () => _delete(asset, true),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: Text(l.mediaDeleteBoth),
                ),
              if (jobs[asset.id] == null)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final mode in MediaQualityMode.values)
                      IconButton(
                        onPressed: _busy || asset.mode == mode
                            ? null
                            : () => _action(
                                () => ref
                                    .read(mediaRepositoryProvider)
                                    .prepare(owner, asset.id, mode),
                              ),
                        tooltip: mode == MediaQualityMode.normal
                            ? l.mediaNormal
                            : l.mediaCompact,
                        icon: Icon(
                          mode == MediaQualityMode.normal
                              ? Icons.hd_outlined
                              : Icons.compress,
                        ),
                      ),
                  ],
                ),
              if (access.cloudAllowed && jobs[asset.id] == null)
                FilledButton(
                  onPressed: _busy || asset.state != MediaAssetState.ready
                      ? null
                      : () => _action(
                          () => ref
                              .read(mediaRepositoryProvider)
                              .enqueueUpload(owner, asset.id),
                        ),
                  child: Text(l.mediaUpload),
                ),
            ],
            if (jobs[asset.id] case final Map<String, Object?> job) ...[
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
                if (job['total_bytes'] case final int total when total > 0)
                  LinearProgressIndicator(
                    value: (job['sent_bytes'] as int? ?? 0) / total,
                  ),
              if (access.cloudAllowed &&
                  const ['retry', 'failed', 'paused'].contains(job['state']))
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _action(
                          () => ref
                              .read(mediaRepositoryProvider)
                              .retryUpload(owner, asset.id),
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
                            .cancelUpload(owner, asset.id),
                  child: Text(l.mediaPause),
                ),
            ],
          ],
        ),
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

/// Each type builds only the visible photo and its immediate page neighbours.
class _PhotoCarousel extends StatefulWidget {
  const new({
    required this.title,
    required this.assets,
    required this.itemBuilder,
    super.key,
  });
  final String title;
  final List<MediaAsset> assets;
  final Widget Function(MediaAsset) itemBuilder;
  @override
  State<_PhotoCarousel> createState() => _PhotoCarouselState();
}

class _PhotoCarouselState extends State<_PhotoCarousel> {
  final controller = PageController();
  int page = 0;
  @override
  void didUpdateWidget(covariant _PhotoCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (page >= widget.assets.length) {
      page = widget.assets.length - 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && controller.hasClients) controller.jumpToPage(page);
      });
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: Text(
              widget.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Text('${page + 1} / ${widget.assets.length}'),
          if (widget.assets.length > 1) ...[
            IconButton(
              tooltip: MaterialLocalizations.of(context).previousPageTooltip,
              onPressed: page == 0
                  ? null
                  : () => controller.previousPage(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                    ),
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: MaterialLocalizations.of(context).nextPageTooltip,
              onPressed: page + 1 >= widget.assets.length
                  ? null
                  : () => controller.nextPage(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                    ),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ],
      ),
      SizedBox(
        height: (MediaQuery.sizeOf(context).height * .65).clamp(360.0, 720.0),
        child: PageView.builder(
          controller: controller,
          itemCount: widget.assets.length,
          findChildIndexCallback: (key) {
            if (key is! ValueKey<String>) return null;
            final index = widget.assets.indexWhere(
              (asset) => asset.id == key.value,
            );
            return index < 0 ? null : index;
          },
          onPageChanged: (value) => setState(() => page = value),
          itemBuilder: (context, index) => SingleChildScrollView(
            key: ValueKey(widget.assets[index].id),
            child: widget.itemBuilder(widget.assets[index]),
          ),
        ),
      ),
    ],
  );
}
