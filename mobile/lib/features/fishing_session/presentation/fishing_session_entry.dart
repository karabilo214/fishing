import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_screen.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class FishingSessionEntry extends ConsumerStatefulWidget {
  const new({this.initialInput, this.allowStart = true, super.key});
  final FishingStartInput? initialInput;
  final bool allowStart;

  @override
  ConsumerState<FishingSessionEntry> createState() =>
      _FishingSessionEntryState();
}

class _FishingSessionEntryState extends ConsumerState<FishingSessionEntry> {
  bool _busy = false;

  void _open() {
    if (widget.initialInput == null) {
      context.go('/fishing');
      return;
    }
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => FishingPhotoScreen(initialInput: widget.initialInput),
      ),
    );
  }

  Future<void> _finish(FishingSession session) async {
    if (_busy) return;
    final access = ref.read(mediaOwnerContextProvider);
    bool current() =>
        mounted &&
        ref.read(fishingOwnerProvider) == session.ownerId &&
        ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
        ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;
    if (!current() || access.ownerId != session.ownerId) return;
    setState(() => _busy = true);
    final l = AppLocalizations.of(context);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l.fishingCompleteTitle),
          content: Text(l.fishingCompleteBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(l.tackleCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l.fishingComplete),
            ),
          ],
        ),
      );
      if (confirmed != true ||
          !current() ||
          ref.read(activeFishingSessionProvider(session.ownerId)).value?.id !=
              session.id) {
        return;
      }
      final result = await ref
          .read(fishingSessionRepositoryProvider)
          .complete(session.ownerId, session.id);
      if (result == null && mounted && current()) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.fishingSaveFailed)));
      }
    } on Object {
      if (mounted && current()) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.fishingSaveFailed)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(fishingOwnerProvider);
    if (owner == null) return const SizedBox.shrink();
    final state = ref.watch(activeFishingSessionProvider(owner));
    if (state.isLoading || state.hasError) return const SizedBox.shrink();
    final active = state.value;
    final l = AppLocalizations.of(context);
    if (active == null) {
      if (!widget.allowStart) return const SizedBox.shrink();
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: const ValueKey('fishing-entry'),
          icon: const Icon(Icons.phishing),
          label: Text(l.fishingStart),
          onPressed: _busy ? null : _open,
        ),
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: FilledButton.icon(
              icon: const Icon(Icons.phishing),
              key: const ValueKey('fishing-entry'),
              onPressed: _busy ? null : _open,
              label: Text(l.fishingGoTo, textAlign: TextAlign.center),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.stop_circle_outlined),
              key: const ValueKey('fishing-entry-finish'),
              onPressed: _busy ? null : () => _finish(active),
              label: Text(l.fishingFinish, textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    );
  }
}
