import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';

/// Existing guest consent also covers the local photo vault, never raw upload.
class MediaGuestData implements GuestDataHandler {
  new(this.resolve);
  final MediaLifecycle Function() resolve;
  @override
  Future<void> prepare() async {}
  @override
  Future<bool> hasData() => resolve().hasLocalPhotos(guestUserId);
  @override
  Future<void> transferTo(String userId) => resolve().transferGuestTo(userId);
  @override
  Future<void> discard() => resolve().discardGuest();
}
