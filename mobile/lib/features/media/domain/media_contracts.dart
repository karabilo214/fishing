import 'package:flutter/foundation.dart' show immutable;

enum MediaPurpose { fish, waterbody, tackle, gallery }

enum MediaQualityMode { normal, compact }

enum MediaAssetState { importing, processing, ready, failed, deleting }

enum MediaUploadState {
  pending,
  processing,
  retry,
  conflict,
  failed,
  synced,
  paused,
  cancelled,
}

/// Local originals are never part of the upload manifest.
@immutable
class MediaOwnerContext {
  const new({
    required this.ownerId,
    required this.cloudAllowed,
    required this.sessionEpoch,
  });
  const new none() : ownerId = null, cloudAllowed = false, sessionEpoch = 0;
  final String? ownerId;
  final bool cloudAllowed;
  final int sessionEpoch;
}

/// Trusted session/guest adapters call these methods; the UI cannot adopt files
/// of another owner by changing a URL or local selection.
abstract interface class MediaLifecycle {
  Future<bool> hasLocalPhotos(String ownerId);
  Future<void> retainOwner(String ownerId);
  Future<void> deleteOwner(String ownerId);
  Future<void> transferGuestTo(String accountId);
  Future<void> discardGuest();
  void invalidateSession();
}
