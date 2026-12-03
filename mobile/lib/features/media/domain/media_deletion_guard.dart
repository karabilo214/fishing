/// Coordinates attachment changes with deletion across the two local databases.
abstract interface class MediaDeletionGuard {
  Future<void> reserveDeletion(String owner, String id);
  Future<void> finishDeletion(String owner, String id);
  Future<bool> deleteLocal(
    String owner,
    String id,
    Future<void> Function() action, {
    bool preserveReferences = false,
  });
}
