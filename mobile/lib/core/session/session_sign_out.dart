import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class SignOutPrompt extends Notifier<bool> {
  @override
  bool build() => false;
  bool begin() {
    if (state) return false;
    state = true;
    return true;
  }

  void finish() {
    if (ref.mounted) state = false;
  }
}

final signOutPromptProvider = NotifierProvider<SignOutPrompt, bool>(
  SignOutPrompt.new,
);

/// Only explicit logout offers deletion. Expiry always retains private photos.
Future<void> requestSignOut(BuildContext context, WidgetRef ref) async {
  final prompt = ref.read(signOutPromptProvider.notifier);
  if (!prompt.begin()) return;
  final epoch = ref.read(sessionEpochProvider);
  try {
    final controller = ref.read(sessionControllerProvider.notifier);
    final hasPhotos = await controller.hasLocalPhotos();
    if (!context.mounted || ref.read(sessionEpochProvider) != epoch) return;
    var deletePhotos = false;
    if (hasPhotos) {
      final l = AppLocalizations.of(context);
      final decision = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(l.mediaSignOutTitle),
          content: Text(l.mediaSignOutMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.mediaSignOutKeep),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                l.mediaSignOutDelete,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ),
      );
      if (!context.mounted ||
          decision == null ||
          ref.read(sessionEpochProvider) != epoch) {
        return;
      }
      deletePhotos = decision;
    }
    await controller.signOut(deleteLocalPhotos: deletePhotos);
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).mediaLocalDataError),
        ),
      );
    }
  } finally {
    prompt.finish();
  }
}
