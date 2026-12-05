import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/network/problem_details.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_processor.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_deletion_guard.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

/// Issued only by the camera import path, never by gallery UUID selection.
final class CameraMediaReceipt {
  new _(
    this.ownerId,
    this.mediaId,
    this.localProcessedSha256,
    this._generation,
    this._epoch,
  );
  final String ownerId;
  final String mediaId;
  final String localProcessedSha256;
  final int _generation;
  final int _epoch;
}

class MediaRepository implements MediaLifecycle {
  new({
    required this.vault,
    required this.api,
    required this.context,
    required this.files,
    required this.processor,
    required this.picker,
    this.canUpload,
    this.deletionGuard,
  });
  final MediaVault vault;
  final ApiClient api;
  final MediaOwnerContext Function() context;
  final MediaFiles files;
  final MediaProcessor processor;
  final ImagePicker picker;
  final Future<bool> Function()? canUpload;
  final MediaDeletionGuard? deletionGuard;
  final Set<CameraMediaReceipt> _cameraReceipts = {};
  int _generation = 0;
  bool _uploading = false;
  bool _wakePending = false;
  bool _closed = false;
  String? _activeUploadId;
  CancelToken? _cancel;
  final Set<CancelToken> _networkOperations = {};
  final Map<String, int> _processing = {};
  bool _owns(String owner) => !_closed && context().ownerId == owner;
  bool _valid(String owner, int generation, int epoch) =>
      generation == _generation &&
      _owns(owner) &&
      context().sessionEpoch == epoch;
  Future<bool> _canNetwork(String owner, int generation, int epoch) async {
    if (!_valid(owner, generation, epoch) || !context().cloudAllowed) {
      return false;
    }
    try {
      final allowed = await (canUpload?.call() ?? Future.value(true));
      return allowed &&
          _valid(owner, generation, epoch) &&
          context().cloudAllowed;
    } on Object {
      return false;
    }
  }

  void dispose() {
    _closed = true;
    invalidateSession();
  }

  @override
  void invalidateSession() {
    _cameraReceipts.clear();
    _generation++;
    _cancel?.cancel('media_session_changed');
    for (final token in _networkOperations.toList()) {
      token.cancel('media_session_changed');
    }
  }

  Stream<List<MediaAsset>> watchAll(String owner) =>
      (vault.select(vault.vaultAssets)
            ..where((row) => row.ownerId.equals(owner))
            ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]))
          .watch()
          .map(
            (rows) => !_owns(owner)
                ? []
                : [
                    for (final row in rows)
                      if (_decode(row.payload) case final MediaAsset asset
                          when asset.ownerId == owner &&
                              asset.id == row.id &&
                              asset.state != MediaAssetState.deleting)
                        asset,
                  ],
          );
  MediaAsset? _decode(String payload) {
    try {
      return MediaAsset.fromJson(jsonDecode(payload) as Map<String, Object?>);
    } on Object {
      return null;
    }
  }

  Future<MediaAsset?> read(String owner, String id) async {
    if (!_owns(owner)) return null;
    return await _readTrusted(owner, id);
  }

  Future<MediaAsset?> _readTrusted(String owner, String id) async {
    final row =
        await (vault.select(vault.vaultAssets)
              ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
            .getSingleOrNull();
    final asset = row == null ? null : _decode(row.payload);
    return asset?.ownerId == owner && asset?.id == id ? asset : null;
  }

  Future<void> _put(MediaAsset asset) => vault
      .into(vault.vaultAssets)
      .insertOnConflictUpdate(
        VaultAssetsCompanion.insert(
          id: asset.id,
          ownerId: asset.ownerId,
          payload: jsonEncode(asset.toJson()),
          updatedAt: DateTime.now().toUtc(),
        ),
      );
  Stream<bool> watchKeepOriginal(String owner) =>
      (vault.select(vault.vaultSettings)
            ..where((row) => row.key.equals('keep_original:$owner')))
          .watchSingleOrNull()
          .map((row) => row?.value != 'false');
  Future<bool> keepOriginal(String owner) async {
    final row =
        await (vault.select(vault.vaultSettings)
              ..where((row) => row.key.equals('keep_original:$owner')))
            .getSingleOrNull();
    return row?.value != 'false';
  }

  Future<void> setKeepOriginal(String owner, bool value) async {
    if (!_owns(owner)) return;
    await vault
        .into(vault.vaultSettings)
        .insertOnConflictUpdate(
          VaultSettingsCompanion.insert(
            key: 'keep_original:$owner',
            value: '$value',
          ),
        );
  }

  Future<Map<String, Object?>?> _pickerIntent(String id) async {
    final row = await (vault.select(
      vault.vaultSettings,
    )..where((row) => row.key.equals('pending_picker'))).getSingleOrNull();
    if (row == null) return null;
    final value = jsonDecode(row.value) as Map<String, Object?>;
    return value['id'] == id ? value : null;
  }

  Future<void> _clearPickerIntent(String id, {bool requireAsset = false}) =>
      vault.transaction(() async {
        final row = await (vault.select(
          vault.vaultSettings,
        )..where((row) => row.key.equals('pending_picker'))).getSingleOrNull();
        if (row == null ||
            (jsonDecode(row.value) as Map<String, Object?>)['id'] != id) {
          return;
        }
        if (requireAsset) {
          final intent = jsonDecode(row.value) as Map<String, Object?>;
          final asset = await _readTrusted(intent['owner_id']! as String, id);
          if (asset == null) return;
          final original = asset.originalPath;
          if (asset.processed == null &&
              (original == null ||
                  !(await files.resolve(original)).existsSync())) {
            return;
          }
        }
        await (vault.delete(vault.vaultSettings)..where(
              (entry) =>
                  entry.key.equals('pending_picker') &
                  entry.value.equals(row.value),
            ))
            .go();
      });

  Future<void> pick(MediaPurpose purpose, ImageSource source) async {
    await pickForAttachment(purpose, source);
  }

  Future<String?> pickForAttachment(
    MediaPurpose purpose,
    ImageSource source,
  ) async {
    final owner = context().ownerId;
    if (owner == null) return null;
    final generation = _generation;
    final epoch = context().sessionEpoch;
    final id = const Uuid().v4();
    final keep = await keepOriginal(owner);
    await vault.transaction(() async {
      if (!_valid(owner, generation, epoch)) return null;
      await vault
          .into(vault.vaultSettings)
          .insertOnConflictUpdate(
            VaultSettingsCompanion.insert(
              key: 'pending_picker',
              value: jsonEncode({
                'id': id,
                'owner_id': owner,
                'purpose': purpose.name,
                'keep_original': keep,
              }),
            ),
          );
    });
    if (!_valid(owner, generation, epoch)) return null;
    final chosen = await picker.pickImage(
      source: source,
      requestFullMetadata: false,
    );
    if (chosen != null) {
      await _importForOwner(
        owner,
        purpose,
        chosen,
        id: id,
        keep: keep,
        pickerIntentId: id,
      );
    }
    await _clearPickerIntent(id, requireAsset: chosen != null);
    if (chosen == null || !_valid(owner, generation, epoch)) return null;
    return await _readTrusted(owner, id) == null ? null : id;
  }

  Future<CameraMediaReceipt?> captureWaterbodyPhoto({
    XFile? cameraImage,
  }) async {
    final owner = context().ownerId;
    if (owner == null) return null;
    final generation = _generation;
    final epoch = context().sessionEpoch;
    final id = cameraImage == null
        ? await pickForAttachment(MediaPurpose.waterbody, ImageSource.camera)
        : await importPicked(owner, MediaPurpose.waterbody, cameraImage);
    if (id == null || !_valid(owner, generation, epoch)) return null;
    final asset = await read(owner, id);
    if (!_valid(owner, generation, epoch)) return null;
    if (asset?.state != MediaAssetState.ready ||
        asset?.processed == null ||
        asset?.purpose != MediaPurpose.waterbody) {
      throw const FormatException('Camera photo is unavailable.');
    }
    final receipt = CameraMediaReceipt._(
      owner,
      id,
      asset!.processed!.sha256,
      generation,
      epoch,
    );
    _cameraReceipts.add(receipt);
    return receipt;
  }

  Future<bool> cameraReceiptCurrent(
    String owner,
    CameraMediaReceipt receipt,
  ) async {
    if (!_cameraReceipts.contains(receipt) ||
        receipt.ownerId != owner ||
        !_valid(owner, receipt._generation, receipt._epoch)) {
      return false;
    }
    final asset = await read(owner, receipt.mediaId);
    return _cameraReceipts.contains(receipt) &&
        _valid(owner, receipt._generation, receipt._epoch) &&
        asset?.state == MediaAssetState.ready &&
        asset?.purpose == MediaPurpose.waterbody &&
        asset?.remoteDeleted == false &&
        asset?.processed?.sha256 == receipt.localProcessedSha256;
  }

  void consumeCameraReceipt(CameraMediaReceipt receipt) =>
      _cameraReceipts.remove(receipt);

  Future<void> recoverPicker() async {
    final row = await (vault.select(
      vault.vaultSettings,
    )..where((entry) => entry.key.equals('pending_picker'))).getSingleOrNull();
    final lost = await picker.retrieveLostData();
    if (row == null || lost.files == null || lost.files!.isEmpty) return;
    final captured = jsonDecode(row.value) as Map<String, Object?>;
    final id = captured['id']! as String;
    final pending = await _pickerIntent(id);
    if (pending == null) return;
    await _importForOwner(
      pending['owner_id']! as String,
      MediaPurpose.values.byName(pending['purpose']! as String),
      lost.files!.first,
      id: id,
      keep: pending['keep_original']! as bool,
      pickerIntentId: id,
    );
    await _clearPickerIntent(id, requireAsset: true);
  }

  /// Direct import requires the active local owner.
  Future<String> importPicked(
    String owner,
    MediaPurpose purpose,
    XFile source, {
    String? id,
    bool? keep,
  }) async {
    if (!_owns(owner)) throw const FormatException('Media owner is inactive.');
    return await _importForOwner(owner, purpose, source, id: id, keep: keep);
  }

  Future<String> _importForOwner(
    String initialOwner,
    MediaPurpose initialPurpose,
    XFile source, {
    String? id,
    bool? keep,
    String? pickerIntentId,
  }) async {
    var owner = initialOwner;
    var purpose = initialPurpose;
    final assetId = id ?? const Uuid().v4();
    final generation = _generation;
    final epoch = context().sessionEpoch;
    final retained = keep ?? await keepOriginal(owner);
    // Serialize private copying with deletion/consented transfer. A delete waits
    // for this bounded file copy, then removes its row and bytes together.
    await vault.transaction(() async {
      var retainOriginal = retained;
      if (pickerIntentId != null) {
        final intent = await _pickerIntent(pickerIntentId);
        if (intent == null) return;
        owner = intent['owner_id']! as String;
        purpose = MediaPurpose.values.byName(intent['purpose']! as String);
        retainOriginal = intent['keep_original']! as bool;
      } else if (!_valid(owner, generation, epoch)) {
        return;
      }
      if (owner != 'guest' && !RegExp(r'^[a-f0-9-]{36}$').hasMatch(owner)) {
        throw const FormatException('Invalid media owner.');
      }
      final collision = await (vault.select(
        vault.vaultAssets,
      )..where((row) => row.id.equals(assetId))).getSingleOrNull();
      if (collision != null) {
        if (collision.ownerId != owner) {
          throw const FormatException('Private media identity conflict.');
        }
        final current = _decode(collision.payload);
        if (current == null ||
            current.processed != null ||
            current.remoteDeleted ||
            current.state == MediaAssetState.deleting) {
          return;
        }
        final original = current.originalPath;
        if (original != null && (await files.resolve(original)).existsSync()) {
          return;
        }
      }
      final asset = MediaAsset(
        id: assetId,
        ownerId: owner,
        purpose: purpose,
        state: MediaAssetState.importing,
        createdAt: DateTime.now().toUtc(),
        originalPath: '$assetId/original.source',
        keepOriginal: retainOriginal,
      );
      await _put(asset);
      try {
        await files.copyOriginal(assetId, source);
      } on Object {
        final current = await _readTrusted(owner, assetId);
        if (current != null && current.state == MediaAssetState.importing) {
          await _put(
            current.copyWith(
              state: MediaAssetState.failed,
              errorCode: 'media_import_failed',
            ),
          );
        }
      }
    });
    if (_owns(owner) && generation == _generation) {
      final current = await read(owner, assetId);
      if (current?.state == MediaAssetState.importing) {
        await prepare(owner, assetId, MediaQualityMode.normal);
      }
    }
    return assetId;
  }

  Future<void> recoverLocalProcessing(String owner) async {
    if (!_owns(owner)) return;
    final assets = await watchAll(owner).first;
    for (final asset in assets) {
      if (asset.state == MediaAssetState.importing ||
          asset.state == MediaAssetState.processing) {
        await prepare(owner, asset.id, asset.mode);
      }
    }
  }

  Future<void> prepare(String owner, String id, MediaQualityMode mode) async {
    if (!_owns(owner) || _processing[id] == _generation) return;
    final generation = _generation;
    _processing[id] = generation;
    final epoch = context().sessionEpoch;
    Directory? output;
    try {
      MediaAsset? asset;
      await vault.transaction(() async {
        if (!_valid(owner, generation, epoch)) return;
        final current = await _readTrusted(owner, id);
        final job = await (vault.select(
          vault.vaultJobs,
        )..where((row) => row.assetId.equals(id))).getSingleOrNull();
        if (!_valid(owner, generation, epoch) ||
            current == null ||
            current.state == MediaAssetState.deleting ||
            job != null) {
          return;
        }
        if (mode == MediaQualityMode.normal &&
            current.normalProcessed != null &&
            current.normalThumbnail != null) {
          await _put(
            current.copyWith(
              mode: mode,
              processed: current.normalProcessed,
              thumbnail: current.normalThumbnail,
              state: MediaAssetState.ready,
              clearError: true,
            ),
          );
          return;
        }
        asset = current;
        await _put(
          current.copyWith(state: MediaAssetState.processing, clearError: true),
        );
      });
      final selected = asset;
      if (selected == null || !_valid(owner, generation, epoch)) return;
      final source =
          selected.originalPath ??
          selected.normalProcessed?.path ??
          selected.processed?.path;
      if (source == null) return;
      output = Directory(
        '${(await files.assetDirectory(id)).path}/staging-${const Uuid().v4()}',
      );
      await output.create(recursive: true);
      final result = await processor.process(
        (await files.resolve(source)).path,
        output.path,
        selected.purpose,
        mode,
      );
      if (!_valid(owner, generation, epoch)) return;
      final processed = await files.commitOutput(
        id,
        mode.name,
        'processed',
        result.processed,
      );
      if (!_valid(owner, generation, epoch)) return;
      final thumbnail = await files.commitOutput(
        id,
        mode.name,
        'thumbnail',
        result.thumbnail,
      );
      var committed = false;
      await vault.transaction(() async {
        if (!_valid(owner, generation, epoch)) return;
        final latest = await _readTrusted(owner, id);
        if (!_valid(owner, generation, epoch) ||
            latest == null ||
            latest.state != MediaAssetState.processing) {
          return;
        }
        await _put(
          latest.copyWith(
            mode: mode,
            processed: processed,
            thumbnail: thumbnail,
            state: MediaAssetState.ready,
            clearError: true,
          ),
        );
        committed = true;
      });
      if (committed &&
          !selected.keepOriginal &&
          selected.originalPath != null &&
          _valid(owner, generation, epoch)) {
        await files.deleteOriginal(selected.originalPath);
        await vault.transaction(() async {
          if (!_valid(owner, generation, epoch)) return;
          final latest = await _readTrusted(owner, id);
          if (!_valid(owner, generation, epoch) ||
              latest == null ||
              latest.state == MediaAssetState.deleting ||
              latest.originalPath != selected.originalPath) {
            return;
          }
          await _put(latest.copyWith(removeOriginal: true));
        });
      }
    } on Object {
      if (!_valid(owner, generation, epoch)) return;
      await vault.transaction(() async {
        if (!_valid(owner, generation, epoch)) return;
        final current = await _readTrusted(owner, id);
        if (current != null &&
            _valid(owner, generation, epoch) &&
            current.state != MediaAssetState.deleting) {
          await _put(
            current.copyWith(
              state: MediaAssetState.failed,
              errorCode: 'media_processing_failed',
            ),
          );
        }
      });
    } finally {
      if (_processing[id] == generation) _processing.remove(id);
      if (output != null && output.existsSync()) {
        await output.delete(recursive: true);
      }
    }
  }

  Stream<Map<String, Map<String, Object?>>> watchUploads(String owner) =>
      (vault.select(
        vault.vaultJobs,
      )..where((row) => row.ownerId.equals(owner))).watch().map(
        (rows) => !_owns(owner)
            ? {}
            : {
                for (final row in rows)
                  row.assetId: jsonDecode(row.payload) as Map<String, Object?>,
              },
      );

  Future<Map<String, Object?>?> uploadStatus(String owner, String id) async {
    if (!_owns(owner)) return null;
    final row =
        await (vault.select(vault.vaultJobs)..where(
              (row) => row.ownerId.equals(owner) & row.assetId.equals(id),
            ))
            .getSingleOrNull();
    return row == null ? null : jsonDecode(row.payload) as Map<String, Object?>;
  }

  Future<void> enqueueUpload(String owner, String id) async {
    if (!_owns(owner) || !context().cloudAllowed || owner == 'guest') return;
    final asset = await read(owner, id);
    if (asset == null ||
        asset.state != MediaAssetState.ready ||
        asset.remoteDeleted ||
        asset.remote != null ||
        asset.processed == null ||
        asset.thumbnail == null) {
      return;
    }
    await vault.transaction(() async {
      final existing = await (vault.select(
        vault.vaultJobs,
      )..where((row) => row.assetId.equals(id))).getSingleOrNull();
      if (existing != null) return;
      await _job(owner, id, {
        'state': MediaUploadState.pending.name,
        'attempts': 0,
        'processed': asset.processed!.toJson(),
        'thumbnail': asset.thumbnail!.toJson(),
        'purpose': asset.purpose.name,
      });
    });
    unawaited(uploadPending());
  }

  Future<void> _job(String owner, String id, Map<String, Object?> payload) =>
      vault
          .into(vault.vaultJobs)
          .insertOnConflictUpdate(
            VaultJobsCompanion.insert(
              assetId: id,
              ownerId: owner,
              payload: jsonEncode(payload),
              updatedAt: DateTime.now().toUtc(),
            ),
          );
  Future<void> retryUpload(String owner, String id) async {
    final job = await uploadStatus(owner, id);
    if (job == null) return;
    await _job(owner, id, {
      ...job,
      'state': MediaUploadState.pending.name,
      'next_attempt_at': null,
      'error_code': null,
    });
    unawaited(uploadPending());
  }

  Future<void> cancelUpload(String owner, String id) async {
    final job = await uploadStatus(owner, id);
    if (job == null) return;
    if (_activeUploadId == id) _cancel?.cancel('media_upload_paused');
    await _job(owner, id, {...job, 'state': MediaUploadState.paused.name});
  }

  Future<void> uploadPending() async {
    if (_closed) return;
    final owner = context().ownerId;
    if (owner == null || owner == 'guest' || !context().cloudAllowed) {
      return;
    }
    if (_uploading) {
      _wakePending = true;
      return;
    }
    _uploading = true;
    final generation = _generation;
    final epoch = context().sessionEpoch;
    try {
      final rows = await (vault.select(
        vault.vaultJobs,
      )..where((row) => row.ownerId.equals(owner))).get();
      for (final row in rows) {
        if (!_valid(owner, generation, epoch)) return;
        final job = jsonDecode(row.payload) as Map<String, Object?>;
        if (job['delete_requested'] != true &&
            !const ['pending', 'processing', 'retry'].contains(job['state'])) {
          continue;
        }
        final next = job['next_attempt_at'] as String?;
        if (next != null &&
            DateTime.parse(next).isAfter(DateTime.now().toUtc())) {
          continue;
        }
        if (job['delete_requested'] == true) {
          await _deleteCloud(owner, row.assetId, job, generation, epoch);
        } else {
          await _upload(owner, row.assetId, job, generation, epoch);
        }
      }
    } on Object {
      // The durable job remains available to the next authenticated worker.
    } finally {
      _uploading = false;
      if (_wakePending && !_closed) {
        _wakePending = false;
        unawaited(uploadPending());
      }
    }
  }

  Future<Map<String, Object?>?> _getMetadata(String owner, String id) async {
    try {
      final response = await api.media.get<Map<String, dynamic>>(
        '/media/$id',
        options: Options(
          followRedirects: false,
          headers: {
            'X-Account-Scope': sha256.convert(utf8.encode(owner)).toString(),
          },
        ),
      );
      return response.data?['data'] as Map<String, Object?>?;
    } on Object catch (error) {
      throw toAppFailure(error);
    }
  }

  Future<void> _upload(
    String owner,
    String id,
    Map<String, Object?> job,
    int generation,
    int epoch,
  ) async {
    final attempts = (job['attempts']! as int) + 1;
    final started = await vault.transaction(() async {
      if (!_valid(owner, generation, epoch)) return false;
      final current = await uploadStatus(owner, id);
      if (current == null ||
          current['delete_requested'] == true ||
          !const [
            'pending',
            'processing',
            'retry',
          ].contains(current['state'])) {
        return false;
      }
      await _job(owner, id, {
        ...current,
        'state': 'processing',
        'attempts': attempts,
      });
      return _valid(owner, generation, epoch);
    });
    if (!started || !await _canNetwork(owner, generation, epoch)) return;
    _activeUploadId = id;
    final cancel = CancelToken();
    _cancel = cancel;
    _networkOperations.add(cancel);
    try {
      Map<String, Object?>? remote;
      if (attempts > 1) {
        if (!await _canNetwork(owner, generation, epoch) ||
            cancel.isCancelled) {
          return;
        }
        try {
          remote = await _getMetadata(owner, id);
        } on ApiFailure catch (error) {
          if (error.status != 404) rethrow;
        }
      }
      if (!_valid(owner, generation, epoch) || cancel.isCancelled) return;
      if (remote == null) {
        final main = MediaFileManifest.fromJson(
          job['processed']! as Map<String, Object?>,
        );
        final thumb = MediaFileManifest.fromJson(
          job['thumbnail']! as Map<String, Object?>,
        );
        final mainFile = await files.resolve(main.path);
        final thumbFile = await files.resolve(thumb.path);
        if ((await sha256.bind(mainFile.openRead()).first).toString() !=
                main.sha256 ||
            (await sha256.bind(thumbFile.openRead()).first).toString() !=
                thumb.sha256) {
          throw const FormatException('Private media checksum mismatch.');
        }
        if (!_valid(owner, generation, epoch) || cancel.isCancelled) return;
        final data = FormData.fromMap({
          'id': id,
          'purpose': job['purpose'],
          'processed_sha256': main.sha256,
          'thumbnail_sha256': thumb.sha256,
          'processed': await MultipartFile.fromFile(
            mainFile.path,
            filename: main.mime == 'image/jpeg'
                ? 'processed.jpg'
                : 'processed.webp',
            contentType: DioMediaType.parse(main.mime),
          ),
          'thumbnail': await MultipartFile.fromFile(
            thumbFile.path,
            filename: thumb.mime == 'image/jpeg'
                ? 'thumbnail.jpg'
                : 'thumbnail.webp',
            contentType: DioMediaType.parse(thumb.mime),
          ),
        });
        if (!_valid(owner, generation, epoch) || cancel.isCancelled) return;
        final latestJob = await uploadStatus(owner, id);
        if (!_valid(owner, generation, epoch) ||
            cancel.isCancelled ||
            latestJob == null ||
            latestJob['state'] == 'paused' ||
            latestJob['delete_requested'] == true) {
          return;
        }
        if (!await _canNetwork(owner, generation, epoch) ||
            cancel.isCancelled) {
          return;
        }
        final response = await api.media.post<Map<String, dynamic>>(
          '/media/upload',
          data: data,
          cancelToken: cancel,
          onSendProgress: (sent, total) => unawaited(
            _progress(owner, id, attempts, sent, total, generation, epoch),
          ),
          options: Options(
            followRedirects: false,
            headers: {
              'X-Account-Scope': sha256.convert(utf8.encode(owner)).toString(),
            },
          ),
        );
        remote = response.data?['data'] as Map<String, Object?>?;
      }
      _validateRemote(id, job, remote);
      if (!_valid(owner, generation, epoch)) return;
      await vault.transaction(() async {
        final current = await uploadStatus(owner, id);
        final asset = await _readTrusted(owner, id);
        if (current == null ||
            asset == null ||
            asset.remoteDeleted ||
            current['delete_requested'] == true ||
            current['state'] == 'paused' ||
            !_valid(owner, generation, epoch)) {
          return;
        }
        await _put(asset.copyWith(remote: remote));
        await _job(owner, id, {
          ...job,
          'state': 'synced',
          'attempts': attempts,
          'error_code': null,
        });
      });
    } on Object catch (error) {
      if (!_valid(owner, generation, epoch)) return;
      final current = await uploadStatus(owner, id);
      if (current == null ||
          current['state'] == 'paused' ||
          current['delete_requested'] == true) {
        return;
      }
      final failure = toAppFailure(error);
      final terminal =
          failure is ApiFailure &&
          failure.status >= 400 &&
          failure.status < 500 &&
          failure.status != 408 &&
          failure.status != 429;
      await _job(owner, id, {
        ...job,
        'attempts': attempts,
        'state': failure is ApiFailure && failure.status == 409
            ? 'conflict'
            : terminal
            ? 'failed'
            : 'retry',
        'next_attempt_at': DateTime.now()
            .toUtc()
            .add(
              Duration(
                seconds: math.min(3600, 5 * (1 << math.min(attempts, 9))),
              ),
            )
            .toIso8601String(),
        'error_code': failure is ApiFailure
            ? failure.code
            : 'media_upload_failed',
      });
    } finally {
      _networkOperations.remove(cancel);
      if (identical(_cancel, cancel)) {
        _cancel = null;
        _activeUploadId = null;
      }
    }
  }

  Future<void> _progress(
    String owner,
    String id,
    int attempt,
    int sent,
    int total,
    int generation,
    int epoch,
  ) async {
    if (!_valid(owner, generation, epoch)) return;
    await vault.transaction(() async {
      final current = await uploadStatus(owner, id);
      if (current == null ||
          current['state'] != 'processing' ||
          current['attempts'] != attempt ||
          !_valid(owner, generation, epoch)) {
        return;
      }
      final previous = current['sent_bytes'] as int? ?? 0;
      if (sent <= previous) return;
      await _job(owner, id, {
        ...current,
        'sent_bytes': sent,
        'total_bytes': total,
      });
    });
  }

  void _validateRemote(
    String id,
    Map<String, Object?> job,
    Map<String, Object?>? remote,
  ) {
    final manifest = remote?['upload_manifest'] as Map<String, Object?>?;
    if (remote == null ||
        remote['id'] != id ||
        remote['visibility'] != 'private' ||
        remote['purpose'] != job['purpose'] ||
        manifest?['purpose'] != job['purpose'] ||
        manifest?['processed_sha256'] != (job['processed']! as Map)['sha256'] ||
        manifest?['thumbnail_sha256'] != (job['thumbnail']! as Map)['sha256'] ||
        remote['version'] is! String) {
      throw const FormatException('Invalid private media response.');
    }
    final variants = remote['variants'];
    if (variants is! List || variants.length != 2) {
      throw const FormatException('Invalid private media variants.');
    }
    final roles = <String>{};
    for (final raw in variants) {
      final value = (raw! as Map).cast<String, Object?>();
      final role = value['variant'];
      if (role is! String ||
          !const ['processed', 'thumbnail'].contains(role) ||
          !roles.add(role) ||
          !const ['image/jpeg', 'image/webp'].contains(value['mime_type']) ||
          !RegExp(r'^[a-f0-9]{64}$')
              .hasMatch(value['sha256'] as String? ?? '') ||
          int.tryParse(value['bytes'] as String? ?? '') == null ||
          value['width'] is! int ||
          value['height'] is! int) {
        throw const FormatException('Invalid private media variants.');
      }
    }
  }

  Future<void> applyRemoteMetadata(
    String owner,
    String id,
    String version,
    Map<String, Object?>? data,
  ) async {
    if (!_owns(owner)) {
      throw const FormatException('Media sync context changed.');
    }
    final generation = _generation;
    final epoch = context().sessionEpoch;
    final incoming = BigInt.tryParse(version);
    if (incoming == null || incoming <= BigInt.zero) {
      throw const FormatException('Invalid media version.');
    }
    await vault.transaction(() async {
      if (!_valid(owner, generation, epoch)) {
        throw const FormatException('Media sync context changed.');
      }
      final identity = await (vault.select(
        vault.vaultAssets,
      )..where((row) => row.id.equals(id))).getSingleOrNull();
      if (identity != null && identity.ownerId != owner) {
        throw const FormatException('Invalid media identity.');
      }
      final current = await _readTrusted(owner, id);
      final marker =
          await (vault.select(vault.vaultSettings)
                ..where((row) => row.key.equals('tombstone:$owner:$id')))
              .getSingleOrNull();
      if (!_valid(owner, generation, epoch)) {
        throw const FormatException('Media sync context changed.');
      }
      final known =
          BigInt.tryParse(current?.remoteVersion ?? marker?.value ?? '0') ??
          BigInt.zero;
      if (incoming < known ||
          (data != null &&
              (marker != null || current?.remoteDeleted == true))) {
        return;
      }
      if (data == null) {
        await vault
            .into(vault.vaultSettings)
            .insertOnConflictUpdate(
              VaultSettingsCompanion.insert(
                key: 'tombstone:$owner:$id',
                value: version,
              ),
            );
        if (current != null) {
          if (current.originalPath == null && current.processed == null) {
            await (vault.delete(vault.vaultAssets)..where(
                  (row) => row.ownerId.equals(owner) & row.id.equals(id),
                ))
                .go();
          } else {
            await _put(
              current.copyWith(
                clearRemote: true,
                remoteDeleted: true,
                remoteVersion: version,
              ),
            );
          }
        }
        final job = await uploadStatus(owner, id);
        if (job != null && job['delete_requested'] != true) {
          await _job(owner, id, {
            ...job,
            'state': 'conflict',
            'error_code': 'media_remote_deleted',
          });
        }
        if (!_valid(owner, generation, epoch)) {
          throw const FormatException('Media sync context changed.');
        }
        return;
      }
      final manifest = data['upload_manifest'] as Map<String, Object?>?;
      _validateRemote(id, {
        'purpose': data['purpose'],
        'processed': {'sha256': manifest?['processed_sha256']},
        'thumbnail': {'sha256': manifest?['thumbnail_sha256']},
      }, data);
      if (data['version'] != version) {
        throw const FormatException('Invalid media version.');
      }
      final asset =
          current ??
          MediaAsset(
            id: id,
            ownerId: owner,
            purpose: MediaPurpose.values.byName(data['purpose']! as String),
            state: MediaAssetState.ready,
            createdAt: DateTime.parse(data['created_at']! as String).toUtc(),
            originalPath: null,
            keepOriginal: true,
          );
      await _put(asset.copyWith(remote: data, remoteVersion: version));
      if (!_valid(owner, generation, epoch)) {
        throw const FormatException('Media sync context changed.');
      }
    });
  }

  Future<void> restoreDownload(String owner, String id) async {
    if (!_owns(owner) || !context().cloudAllowed) return;
    final generation = _generation;
    final epoch = context().sessionEpoch;
    final asset = await read(owner, id);
    if (asset?.remote == null || asset!.remoteDeleted) return;
    final version = asset.remoteVersion;
    final directory = await files.assetDirectory(id);
    final manifests = <String, MediaFileManifest>{};
    final cancel = CancelToken();
    _networkOperations.add(cancel);
    try {
      for (final raw in asset.remote!['variants']! as List) {
        final variant = (raw! as Map).cast<String, Object?>();
        final role = variant['variant']! as String;
        if (!_valid(owner, generation, epoch) || cancel.isCancelled) return;
        if (!await _canNetwork(owner, generation, epoch) ||
            cancel.isCancelled) {
          return;
        }
        final response = await api.media.get<ResponseBody>(
          '/media/$id/variants/$role',
          cancelToken: cancel,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            headers: {
              'X-Account-Scope': sha256.convert(utf8.encode(owner)).toString(),
            },
          ),
        );
        if (!_valid(owner, generation, epoch) || cancel.isCancelled) return;
        final expectedBytes = int.parse(variant['bytes']! as String);
        if (expectedBytes <= 0 || expectedBytes > 100 * 1024 * 1024) {
          throw const FormatException('Invalid private media byte count.');
        }
        final staging = File(
          '${directory.path}/download-${const Uuid().v4()}.part',
        );
        final sink = staging.openWrite();
        var bytes = 0;
        try {
          await for (final chunk in response.data!.stream) {
            if (!_valid(owner, generation, epoch) || cancel.isCancelled) return;
            bytes += chunk.length;
            if (bytes > expectedBytes) {
              throw const FormatException('Invalid private media byte count.');
            }
            sink.add(chunk);
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        if (bytes != expectedBytes ||
            (await sha256.bind(staging.openRead()).first).toString() !=
                variant['sha256']) {
          throw const FormatException('Invalid private media checksum.');
        }
        manifests[role] = await files.commitOutput(
          id,
          'remote',
          role,
          ProcessedMediaFile(
            path: staging.path,
            mime: variant['mime_type']! as String,
            width: variant['width']! as int,
            height: variant['height']! as int,
            targetMet: true,
          ),
          downloaded: true,
        );
      }
      await vault.transaction(() async {
        if (!_valid(owner, generation, epoch)) return;
        final current = await _readTrusted(owner, id);
        if (current == null ||
            current.remoteDeleted ||
            current.remoteVersion != version) {
          return;
        }
        await _put(
          current.copyWith(
            processed: manifests['processed'],
            thumbnail: manifests['thumbnail'],
            state: MediaAssetState.ready,
          ),
        );
      });
    } finally {
      _networkOperations.remove(cancel);
    }
  }

  Future<void> deleteCloudPhoto(String owner, String id) async {
    final generation = _generation;
    final epoch = context().sessionEpoch;
    if (!_owns(owner) || !context().cloudAllowed || owner == 'guest') return;
    final asset = await read(owner, id);
    if (asset == null) return;
    final existing = await uploadStatus(owner, id);
    final manifest = asset.remote?['upload_manifest'] as Map<String, Object?>?;
    if (!_valid(owner, generation, epoch)) return;
    if (existing == null && manifest == null) {
      await _completeCloudDeletion(
        owner,
        id,
        generation: generation,
        epoch: epoch,
      );
      return;
    }
    await deletionGuard?.reserveDeletion(owner, id);
    if (!_valid(owner, generation, epoch)) {
      // Another session may already have adopted the same durable intent.
      // Only acknowledged deletion clears it; the owner can retry explicitly.
      return;
    }
    if (_activeUploadId == id) _cancel?.cancel('media_delete_requested');
    await _job(owner, id, {
      ...?existing,
      'purpose': asset.purpose.name,
      'processed':
          existing?['processed'] ?? {'sha256': manifest?['processed_sha256']},
      'thumbnail':
          existing?['thumbnail'] ?? {'sha256': manifest?['thumbnail_sha256']},
      'attempts': existing?['attempts'] ?? 0,
      'delete_requested': true,
      'had_remote': asset.remote != null,
      'state': 'delete_pending',
      'next_attempt_at': null,
    });
    unawaited(uploadPending());
  }

  Future<void> _deleteCloud(
    String owner,
    String id,
    Map<String, Object?> job,
    int generation,
    int epoch,
  ) async {
    try {
      Map<String, Object?>? remote;
      try {
        if (!await _canNetwork(owner, generation, epoch)) return;
        remote = await _getMetadata(owner, id);
      } on ApiFailure catch (error) {
        if (error.status != 404) rethrow;
        if (job['had_remote'] != true) {
          throw const FormatException('Media upload outcome remains unknown.');
        }
      }
      if (!_valid(owner, generation, epoch)) return;
      if (remote != null) {
        _validateRemote(id, job, remote);
        if (!await _canNetwork(owner, generation, epoch)) return;
        await api.media.delete<Object?>(
          '/media/$id',
          data: {'base_version': remote['version']},
          options: Options(
            followRedirects: false,
            headers: {
              'X-Account-Scope': sha256.convert(utf8.encode(owner)).toString(),
            },
          ),
        );
      }
      if (!_valid(owner, generation, epoch)) return;
      await applyRemoteMetadata(
        owner,
        id,
        remote?['version'] as String? ??
            (await read(owner, id))?.remoteVersion ??
            '1',
        null,
      );
      await _completeCloudDeletion(
        owner,
        id,
        generation: generation,
        epoch: epoch,
      );
    } on Object {
      if (_valid(owner, generation, epoch)) {
        await _job(owner, id, {
          ...job,
          'state': 'delete_pending',
          'next_attempt_at': DateTime.now()
              .toUtc()
              .add(const Duration(seconds: 30))
              .toIso8601String(),
          'error_code': 'media_delete_pending',
        });
      }
    }
  }

  Future<void> _completeCloudDeletion(
    String owner,
    String id, {
    required int generation,
    required int epoch,
  }) async {
    Future<void> finishLocal() async {
      if (!_valid(owner, generation, epoch)) return;
      await _deleteLocal(owner, onlyId: id);
      // Local deletion invalidates this repository once itself. Any additional
      // invalidation or identity change belongs to another session/action.
      if (!_valid(owner, generation + 1, epoch)) return;
      // A previous local-only removal can leave no asset row to drive cleanup.
      await (vault.delete(
            vault.vaultJobs,
          )..where((row) => row.ownerId.equals(owner) & row.assetId.equals(id)))
          .go();
      await deletionGuard?.finishDeletion(owner, id);
    }

    final guard = deletionGuard;
    if (guard == null) {
      await finishLocal();
    } else {
      await guard.deleteLocal(owner, id, finishLocal);
    }
  }

  @override
  Future<bool> hasLocalPhotos(String owner) async {
    final rows = await (vault.select(
      vault.vaultAssets,
    )..where((row) => row.ownerId.equals(owner))).get();
    final pending = await (vault.select(
      vault.vaultSettings,
    )..where((row) => row.key.equals('pending_picker'))).getSingleOrNull();
    if (pending != null &&
        (jsonDecode(pending.value) as Map<String, Object?>)['owner_id'] ==
            owner) {
      return true;
    }
    return rows.any((row) {
      final asset = _decode(row.payload);
      return asset != null &&
          asset.ownerId == owner &&
          (asset.originalPath != null ||
              asset.processed != null ||
              asset.state == MediaAssetState.deleting);
    });
  }

  @override
  Future<void> retainOwner(String owner) async {
    invalidateSession();
    final rows = await (vault.select(
      vault.vaultJobs,
    )..where((row) => row.ownerId.equals(owner))).get();
    for (final row in rows) {
      final job = jsonDecode(row.payload) as Map<String, Object?>;
      if (job['state'] != 'synced') {
        await _job(owner, row.assetId, {...job, 'state': 'paused'});
      }
    }
  }

  @override
  Future<void> deleteOwner(String owner) => _deleteLocal(owner);

  Future<void> deleteLocalPhoto(
    String owner,
    String id, {
    bool preserveReferences = false,
  }) async {
    final generation = _generation;
    final epoch = context().sessionEpoch;
    if (!_valid(owner, generation, epoch)) return;
    final guard = deletionGuard;
    if (guard == null) {
      await _deleteLocal(owner, onlyId: id, preserveCloudDelete: true);
      return;
    }
    await guard.deleteLocal(owner, id, () async {
      if (_valid(owner, generation, epoch)) {
        await _deleteLocal(owner, onlyId: id, preserveCloudDelete: true);
      }
    }, preserveReferences: preserveReferences);
  }

  Future<void> _deleteLocal(
    String owner, {
    String? onlyId,
    bool preserveCloudDelete = false,
  }) async {
    invalidateSession();
    final generation = _generation;
    final rows =
        await (vault.select(vault.vaultAssets)..where(
              (row) =>
                  row.ownerId.equals(owner) &
                  (onlyId == null
                      ? const Constant(true)
                      : row.id.equals(onlyId)),
            ))
            .get();
    await vault.transaction(() async {
      if (onlyId == null) {
        final pending = await (vault.select(
          vault.vaultSettings,
        )..where((row) => row.key.equals('pending_picker'))).getSingleOrNull();
        if (pending != null &&
            (jsonDecode(pending.value) as Map<String, Object?>)['owner_id'] ==
                owner) {
          await (vault.delete(
            vault.vaultSettings,
          )..where((row) => row.key.equals('pending_picker'))).go();
        }
      }
      for (final row in rows) {
        final asset = _decode(row.payload);
        if (asset == null || asset.ownerId != owner || asset.id != row.id) {
          continue;
        }
        await _put(asset.copyWith(state: MediaAssetState.deleting));
      }
      final jobs =
          await (vault.select(vault.vaultJobs)..where(
                (row) =>
                    row.ownerId.equals(owner) &
                    (onlyId == null
                        ? const Constant(true)
                        : row.assetId.equals(onlyId)),
              ))
              .get();
      for (final row in jobs) {
        final job = jsonDecode(row.payload) as Map<String, Object?>;
        if (preserveCloudDelete && job['delete_requested'] == true) continue;
        await _job(owner, row.assetId, {...job, 'state': 'paused'});
      }
    });
    for (final row in rows) {
      if (generation != _generation) {
        throw const FormatException('Media deletion session changed.');
      }
      final asset = await _readTrusted(owner, row.id);
      if (asset?.state != MediaAssetState.deleting) continue;
      await files.deleteAsset(row.id);
      await vault.transaction(() async {
        final current = await _readTrusted(owner, row.id);
        if (current?.state != MediaAssetState.deleting ||
            generation != _generation) {
          return;
        }
        final job = await uploadStatus(owner, row.id);
        if (!preserveCloudDelete || job?['delete_requested'] != true) {
          await (vault.delete(vault.vaultJobs)..where(
                (value) =>
                    value.ownerId.equals(owner) & value.assetId.equals(row.id),
              ))
              .go();
        }
        if (current!.remote != null) {
          await _put(
            current.copyWith(state: MediaAssetState.ready, clearLocal: true),
          );
        } else {
          await (vault.delete(vault.vaultAssets)..where(
                (value) =>
                    value.ownerId.equals(owner) & value.id.equals(row.id),
              ))
              .go();
        }
      });
    }
  }

  @override
  Future<void> transferGuestTo(String accountId) async {
    if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(accountId)) {
      throw const FormatException('Invalid media owner.');
    }
    final generation = _generation;
    await vault.transaction(() async {
      final rows = await (vault.select(
        vault.vaultAssets,
      )..where((row) => row.ownerId.equals('guest'))).get();
      for (final row in rows) {
        if (generation != _generation) {
          throw const FormatException('Media transfer session changed.');
        }
        final asset = _decode(row.payload);
        if (asset == null ||
            asset.ownerId != 'guest' ||
            asset.id != row.id ||
            asset.state == MediaAssetState.deleting) {
          continue;
        }
        await _put(asset.copyWith(ownerId: accountId));
      }
      final pending = await (vault.select(
        vault.vaultSettings,
      )..where((row) => row.key.equals('pending_picker'))).getSingleOrNull();
      if (pending != null) {
        final intent = jsonDecode(pending.value) as Map<String, Object?>;
        if (intent['owner_id'] == 'guest') {
          await vault
              .into(vault.vaultSettings)
              .insertOnConflictUpdate(
                VaultSettingsCompanion.insert(
                  key: 'pending_picker',
                  value: jsonEncode({...intent, 'owner_id': accountId}),
                ),
              );
        }
      }
    });
  }

  @override
  Future<void> discardGuest() => deleteOwner('guest');
}
