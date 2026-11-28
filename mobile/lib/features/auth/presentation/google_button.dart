import 'package:fishtactix/app/messenger.dart';
import 'package:fishtactix/core/locale/locale_controller.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:fishtactix/features/auth/data/google_sign_in_service.dart';
import 'package:fishtactix/features/auth/presentation/failure_message.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// "Continue with Google": signs in or signs up in one step.
class GoogleButton extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends ConsumerState<GoogleButton> {
  bool _busy = false;

  Future<void> _signIn() async {
    final l10n = AppLocalizations.of(context);
    final source = ref.read(googleIdTokenSourceProvider);

    if (!source.isConfigured) {
      showMessage(l10n.errorGoogleUnavailable);
      return;
    }

    final locale =
        ref.read(localeControllerProvider)?.languageCode ??
        Localizations.localeOf(context).languageCode;

    setState(() => _busy = true);
    try {
      final idToken = await source.idToken();
      final result = await ref
          .read(authRepositoryProvider)
          .google(idToken: idToken, locale: locale);
      await ref.read(sessionControllerProvider.notifier).signedIn(result);
      if (result.deletionCancelled) {
        showMessage(l10n.deletionCancelled);
      }
    } on GoogleSignInCancelled {
      // The user closed the account picker.
    } on AppFailure catch (e) {
      showMessage(failureMessage(l10n, e));
    } on Object {
      showMessage(l10n.errorGoogleFailed);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return FilledButton(
      // Google's light button (branding guidelines): white fill, #747775
      // outline, #1F1F1F text — visible on light and dark backgrounds.
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1F1F1F),
        side: const BorderSide(color: Color(0xFF747775)),
      ),
      onPressed: _busy ? null : _signIn,
      child: _busy
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Official logo, see assets/google/README.md.
                Image.asset(
                  'assets/google/g_logo.png',
                  width: 20,
                  height: 20,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 10),
                Flexible(child: Text(l10n.continueWithGoogle)),
              ],
            ),
    );
  }
}
