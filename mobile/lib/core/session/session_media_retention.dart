import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Photos can be the only copy; session expiry must never erase them.
abstract interface class SessionMediaRetention {
  Future<bool> hasLocalPhotos(String ownerId);
  Future<void> retainOwner(String ownerId);
  Future<void> deleteOwner(String ownerId);
  void invalidateSession();
}

class NoSessionMedia implements SessionMediaRetention {
  @override
  Future<bool> hasLocalPhotos(String ownerId) async => false;
  @override
  Future<void> retainOwner(String ownerId) async {}
  @override
  Future<void> deleteOwner(String ownerId) async {}
  @override
  void invalidateSession() {}
}

final sessionMediaRetentionProvider = Provider<SessionMediaRetention>(
  (ref) => NoSessionMedia(),
);

/// Safe error: underlying storage paths and original names must not escape.
class SessionPhotoDeletionFailure implements Exception {
  const new();
  @override
  String toString() => 'Local photo deletion could not complete.';
}
