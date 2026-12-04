import 'package:fishtactix/features/fishing_pressure/data/pressure_consent.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class PressureConsentTile extends ConsumerWidget {
  const new({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(mediaOwnerContextProvider);
    final owner = access.ownerId;
    if (owner == null || !access.cloudAllowed) return const SizedBox.shrink();
    final saved = ref.watch(pressureConsentProvider(owner));
    final value = saved.value;
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.pressureConsentTitle),
          subtitle: Text(l.pressureConsentBody),
          value: value?.enabled ?? false,
          onChanged: value?.version == null
              ? null
              : (enabled) async {
                  try {
                    final ok = await ref
                        .read(pressureConsentRepositoryProvider)
                        .setEnabled(owner, enabled);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l.fishingSaveFailed)),
                      );
                    }
                  } on Object {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l.fishingSaveFailed)),
                      );
                    }
                  }
                },
        ),
        if (value?.pending == true) Text(l.pressureConsentPending),
        if (value?.conflict == true && value?.pending != true)
          Text(l.pressureConsentConflict),
        if (saved.hasError || value?.failed == true) Text(l.fishingSaveFailed),
      ],
    );
  }
}
