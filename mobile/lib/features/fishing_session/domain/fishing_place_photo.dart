import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';

class FishingPlacePhoto {
  new({
    required this.ownerId,
    required this.id,
    required this.sessionId,
    required this.mediaId,
    required this.version,
    required this.localProcessedSha256,
    required this.linkedAt,
    required this.source,
    this.canonicalSourceSha256,
    this.deleted = false,
  }) {
    final uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    final sha = RegExp(r'^[0-9a-f]{64}$');
    if (ownerId != 'guest' && !uuid.hasMatch(ownerId) ||
        !uuid.hasMatch(id) ||
        !uuid.hasMatch(sessionId) ||
        !uuid.hasMatch(mediaId) ||
        version < 1 ||
        !linkedAt.isUtc ||
        !const ['camera', 'gallery'].contains(source) ||
        !sha.hasMatch(localProcessedSha256) ||
        canonicalSourceSha256 != null &&
            !sha.hasMatch(canonicalSourceSha256!)) {
      throw const FormatException('Invalid place photo link.');
    }
  }
  factory fromJson(Map<String, Object?> data) {
    if (data['schema_version'] != 'fishing-place-photo/v1') {
      throw const FormatException('Unknown place photo link.');
    }
    final time = data['linked_at'];
    if (time is! String) throw const FormatException('Invalid link time.');
    final linked = DateTime.tryParse(time);
    if (linked == null || !linked.isUtc) {
      throw const FormatException('Invalid link time.');
    }
    return FishingPlacePhoto(
      ownerId: data['owner_id']! as String,
      id: data['id']! as String,
      sessionId: data['session_id']! as String,
      mediaId: data['media_id']! as String,
      version: data['version']! as int,
      localProcessedSha256: data['local_processed_sha256']! as String,
      canonicalSourceSha256: data['canonical_source_sha256'] as String?,
      linkedAt: linked,
      source: data['source']! as String,
      deleted: data['deleted']! as bool,
    );
  }
  final String ownerId;
  final String id;
  final String sessionId;
  final String mediaId;
  final String localProcessedSha256;
  final String source;
  final String? canonicalSourceSha256;
  final int version;
  final bool deleted;

  /// Link commit time, never claimed to be camera exposure/EXIF time.
  final DateTime linkedAt;
  Map<String, Object?> toJson() => {
    'schema_version': 'fishing-place-photo/v1',
    'owner_id': ownerId,
    'id': id,
    'session_id': sessionId,
    'media_id': mediaId,
    'version': version,
    'local_processed_sha256': localProcessedSha256,
    'canonical_source_sha256': canonicalSourceSha256,
    'linked_at': linkedAt.toIso8601String(),
    'source': source,
    'deleted': deleted,
  };
}

enum FishingPlacePhotoStatus {
  captured,
  cancelled,
  unavailable,
  referencesUnavailable,
  conflict,
}

class FishingPlaceCaptureResult {
  const new(
    this.status, {
    this.session,
    this.photo,
    this.sessionCreated = false,
  });
  final FishingPlacePhotoStatus status;
  final bool sessionCreated;
  final FishingSession? session;
  final FishingPlacePhoto? photo;
}
