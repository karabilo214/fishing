import 'package:fishtactix/core/locale/locale_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Language names are shown in their own language, as is customary.
const languageNames = {
  'en': 'English',
  'de': 'Deutsch',
  'ru': 'Русский',
  'uk': 'Українська',
};

class LanguageMenu extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    return PopupMenuButton<String>(
      tooltip: l10n.languageLabel,
      icon: const Icon(Icons.language),
      onSelected: (code) => ref
          .read(localeControllerProvider.notifier)
          .select(code.isEmpty ? null : Locale(code)),
      itemBuilder: (context) => [
        PopupMenuItem(value: '', child: Text(l10n.languageSystem)),
        for (final code in supportedLanguageCodes)
          PopupMenuItem(value: code, child: Text(languageNames[code]!)),
      ],
    );
  }
}
