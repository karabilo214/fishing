import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter/foundation.dart' show immutable;

@immutable
class MediaFileManifest {
  const new({
    required this.path,
    required this.mime,
    required this.width,
    required this.height,
    required this.bytes,
    required this.sha256,
    required this.targetMet,
  });
  factory fromJson(Map<String, Object?> json) {
    final value = MediaFileManifest(
      path: json['path']! as String,
      mime: json['mime']! as String,
      width: json['width']! as int,
      height: json['height']! as int,
      bytes: json['bytes']! as int,
      sha256: json['sha256']! as String,
      targetMet: json['target_met']! as bool,
    );
    if (value.path.contains('..') ||
        value.path.startsWith('/') ||
        !const ['image/jpeg', 'image/webp'].contains(value.mime) ||
        value.width <= 0 ||
        value.height <= 0 ||
        value.bytes <= 0 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(value.sha256)) {
      throw const FormatException('Invalid private media manifest.');
    }
    return value;
  }
  final String path;
  final String mime;
  final String sha256;
  final int width;
  final int height;
  final int bytes;
  final bool targetMet;
  Map<String, Object?> toJson() => {
    'path': path,
    'mime': mime,
    'width': width,
    'height': height,
    'bytes': bytes,
    'sha256': sha256,
    'target_met': targetMet,
  };
}

@immutable
class MediaAsset {
  const new({
    required this.id,
    required this.ownerId,
    required this.purpose,
    required this.state,
    required this.createdAt,
    required this.originalPath,
    required this.keepOriginal,
    this.mode = MediaQualityMode.normal,
    this.processed,
    this.thumbnail,
    this.errorCode,
    this.remote,
    this.normalProcessed,
    this.normalThumbnail,
    this.remoteVersion,
    this.remoteDeleted = false,
  });
  factory fromJson(Map<String, Object?> json) => MediaAsset(
    id: json['id']! as String,
    ownerId: json['owner_id']! as String,
    purpose: MediaPurpose.values.byName(json['purpose']! as String),
    state: MediaAssetState.values.byName(json['state']! as String),
    createdAt: DateTime.parse(json['created_at']! as String).toUtc(),
    originalPath: json['original_path'] as String?,
    keepOriginal: json['keep_original']! as bool,
    mode: MediaQualityMode.values.byName(json['mode']! as String),
    processed: json['processed'] == null
        ? null
        : MediaFileManifest.fromJson(
            json['processed']! as Map<String, Object?>,
          ),
    thumbnail: json['thumbnail'] == null
        ? null
        : MediaFileManifest.fromJson(
            json['thumbnail']! as Map<String, Object?>,
          ),
    errorCode: json['error_code'] as String?,
    remote: json['remote'] as Map<String, Object?>?,
    remoteVersion: json['remote_version'] as String?,
    remoteDeleted: json['remote_deleted'] as bool? ?? false,
    normalProcessed: json['normal_processed'] == null
        ? null
        : MediaFileManifest.fromJson(
            json['normal_processed']! as Map<String, Object?>,
          ),
    normalThumbnail: json['normal_thumbnail'] == null
        ? null
        : MediaFileManifest.fromJson(
            json['normal_thumbnail']! as Map<String, Object?>,
          ),
  );
  final String id;
  final String ownerId;
  final MediaPurpose purpose;
  final MediaAssetState state;
  final DateTime createdAt;
  final String? originalPath;
  final String? errorCode;
  final bool keepOriginal;
  final MediaQualityMode mode;
  final MediaFileManifest? processed;
  final MediaFileManifest? thumbnail;
  final MediaFileManifest? normalProcessed;
  final MediaFileManifest? normalThumbnail;

  /// Canonical server hashes are distinct from the immutable upload input SHA.
  final Map<String, Object?>? remote;
  final String? remoteVersion;
  final bool remoteDeleted;
  Map<String, Object?> toJson() => {
    'schema_version': 'private-media/v1',
    'id': id,
    'owner_id': ownerId,
    'purpose': purpose.name,
    'state': state.name,
    'created_at': createdAt.toUtc().toIso8601String(),
    'original_path': originalPath,
    'keep_original': keepOriginal,
    'mode': mode.name,
    'processed': processed?.toJson(),
    'thumbnail': thumbnail?.toJson(),
    'error_code': errorCode,
    'remote': remote,
    'remote_version': remoteVersion,
    'remote_deleted': remoteDeleted,
    'normal_processed': normalProcessed?.toJson(),
    'normal_thumbnail': normalThumbnail?.toJson(),
  };
  MediaAsset copyWith({
    String? ownerId,
    MediaAssetState? state,
    MediaQualityMode? mode,
    MediaFileManifest? processed,
    MediaFileManifest? thumbnail,
    String? errorCode,
    bool clearError = false,
    bool removeOriginal = false,
    bool clearLocal = false,
    bool clearRemote = false,
    String? remoteVersion,
    bool? remoteDeleted,
    Map<String, Object?>? remote,
  }) => MediaAsset(
    id: id,
    ownerId: ownerId ?? this.ownerId,
    purpose: purpose,
    state: state ?? this.state,
    createdAt: createdAt,
    originalPath: removeOriginal || clearLocal ? null : originalPath,
    keepOriginal: keepOriginal,
    mode: mode ?? this.mode,
    processed: clearLocal ? null : processed ?? this.processed,
    thumbnail: clearLocal ? null : thumbnail ?? this.thumbnail,
    errorCode: clearError ? null : errorCode ?? this.errorCode,
    remote: clearRemote ? null : remote ?? this.remote,
    remoteVersion:
        remoteVersion ?? remote?['version'] as String? ?? this.remoteVersion,
    remoteDeleted: remoteDeleted ?? this.remoteDeleted,
    normalProcessed: clearLocal
        ? null
        : (mode ?? this.mode) == MediaQualityMode.normal
        ? processed ?? normalProcessed
        : normalProcessed,
    normalThumbnail: clearLocal
        ? null
        : (mode ?? this.mode) == MediaQualityMode.normal
        ? thumbnail ?? normalThumbnail
        : normalThumbnail,
  );
}
