import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/app/widgets/language_menu.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/features/auth/presentation/google_button.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// First screen: what the app does and how to start. Registration is
/// optional (roadmap 1.6.11), so starting right away is the main action.
/// Illustrations from the mock-ups come later (the kit has only low-res
/// references).
class WelcomeScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(actions: const [LanguageMenu()]),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Image.asset(
                        'assets/branding/app_icon.png',
                        width: 112,
                        height: 112,
                        semanticLabel: l10n.appTitle,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.appTitle,
                    style: theme.textTheme.headlineLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.welcomeTitle,
                    style: theme.textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  _Feature(
                    icon: Icons.insights,
                    title: l10n.welcomeForecastTitle,
                    body: l10n.welcomeForecastBody,
                  ),
                  _Feature(
                    icon: Icons.map_outlined,
                    title: l10n.welcomeMapsTitle,
                    body: l10n.welcomeMapsBody,
                  ),
                  _Feature(
                    icon: Icons.menu_book_outlined,
                    title: l10n.welcomeDiaryTitle,
                    body: l10n.welcomeDiaryBody,
                  ),
                  const SizedBox(height: 28),
                  FilledButton(
                    onPressed: () => ref
                        .read(sessionControllerProvider.notifier)
                        .continueAsGuest(),
                    child: Text(l10n.startAsGuest),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.welcomeAccountHint,
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  const GoogleButton(),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => context.push(AppRoutes.login),
                    child: Text(l10n.signInWithEmail),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => context.push(AppRoutes.register),
                    child: Text(l10n.registerWithEmail),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const new({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 32, color: theme.colorScheme.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(body, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
