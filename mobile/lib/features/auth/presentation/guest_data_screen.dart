import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/auth/presentation/widgets/auth_scaffold.dart';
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

  Future<void> _resolve({required bool transfer}) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .resolveGuestData(transfer: transfer);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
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
