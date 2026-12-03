import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/auth/data/guest_transfer_access.dart';
import 'package:fishtactix/features/auth/presentation/widgets/auth_scaffold.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shown once after signing in on a phone with guest data: move it into the
/// account (synchronised) or delete it and start from a clean slate.
class GuestDataScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<GuestDataScreen> createState() => _GuestDataScreenState();
}

class _GuestDataScreenState extends ConsumerState<GuestDataScreen> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _resolve({required bool transfer}) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    final epoch = ref.read(sessionEpochProvider).value;
    try {
      final controller = ref.read(sessionControllerProvider.notifier);
      String? keep;
      if (transfer) {
        final conflict = await controller.guestFishingTransferConflict();
        if (!mounted || ref.read(sessionEpochProvider).value != epoch) return;
        if (conflict != null) {
          keep = await _chooseFishingSession(conflict, epoch);
          if (!mounted ||
              keep == null ||
              ref.read(sessionEpochProvider).value != epoch) {
            return;
          }
        }
      }
      await controller.resolveGuestData(
        transfer: transfer,
        keepActiveFishingSessionId: keep,
      );
    } on Object {
      if (mounted && ref.read(sessionEpochProvider).value == epoch) {
        setState(() => _failed = true);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<String?> _chooseFishingSession(
    FishingTransferConflict conflict,
    int epoch,
  ) async {
    final pending = ref.read(sessionControllerProvider);
    if (pending is! ConfirmGuestData) return null;
    final access = GuestTransferAccess(ref.read(appDatabaseProvider));
    final identity = await access.capture(pending.account.id);
    if (!mounted ||
        identity == null ||
        ref.read(sessionEpochProvider).value != epoch) {
      return null;
    }
    final l10n = AppLocalizations.of(context);
    String label(String owner, FishingSession value) {
      final date = value.startedAt.toLocal();
      final local = MaterialLocalizations.of(context);
      final place = value.input.placeName ?? value.input.waterbodyId ?? '';
      final time = local.formatTimeOfDay(TimeOfDay.fromDateTime(date));
      return '$owner: $place\n${local.formatMediumDate(date)} $time';
    }

    return await showDialog<String>(
      context: context,
      builder: (dialogContext) => Consumer(
        builder: (context, ref, _) {
          if (ref.watch(sessionEpochProvider).value != epoch) {
            return AlertDialog(
              title: Text(l10n.fishingTransferFailed),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(l10n.fishingTransferCancel),
                ),
              ],
            );
          }
          return StreamBuilder<bool>(
            stream: access.watch(identity),
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const AlertDialog(
                  content: SizedBox(
                    height: 48,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                );
              }
              if (snapshot.data != true) {
                return AlertDialog(
                  title: Text(l10n.fishingTransferFailed),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: Text(l10n.fishingTransferCancel),
                    ),
                  ],
                );
              }
              return AlertDialog(
                scrollable: true,
                title: Text(l10n.fishingTransferTitle),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.fishingTransferBody),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: () =>
                          Navigator.pop(dialogContext, conflict.guest.id),
                      child: Text(
                        label(l10n.fishingTransferGuest, conflict.guest),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () =>
                          Navigator.pop(dialogContext, conflict.account.id),
                      child: Text(
                        label(l10n.fishingTransferAccount, conflict.account),
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text(l10n.fishingTransferCancel),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(sessionControllerProvider);
    final email = session is ConfirmGuestData ? session.account.email : '';

    return AuthScaffold(
      title: l10n.guestDataTitle,
      subtitle: l10n.guestDataBody(email),
      children: [
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              l10n.fishingTransferFailed,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : () => _resolve(transfer: true),
          child: Text(l10n.guestDataTransfer),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _busy ? null : () => _resolve(transfer: false),
          child: Text(l10n.guestDataDiscard),
        ),
      ],
    );
  }
}
