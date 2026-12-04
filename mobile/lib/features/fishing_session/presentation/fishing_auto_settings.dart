import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_completion_repository.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishingAutoSettingsTile extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(mediaOwnerContextProvider);
    if (access.ownerId == null) return const SizedBox.shrink();
    return _OwnerSettings(
      key: ValueKey((access.ownerId, access.sessionEpoch)),
      access: access,
    );
  }
}

class _OwnerSettings extends ConsumerStatefulWidget {
  const new({required this.access, super.key});
  final MediaOwnerContext access;
  @override
  ConsumerState<_OwnerSettings> createState() => _SettingsState();
}

class _SettingsState extends ConsumerState<_OwnerSettings> {
  MediaOwnerContext get access => widget.access;
  bool busy = false;
  bool get current =>
      mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == access.sessionEpoch;
  Future<void> change(bool enabled) async {
    final owner = access.ownerId;
    if (!current || owner == null || busy) return;
    final l = AppLocalizations.of(context);
    setState(() => busy = true);
    try {
      final saved = await ref
          .read(fishingAutoCompletionRepositoryProvider)
          .setEnabled(owner, enabled);
      if (mounted && current && !saved) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.fishingSaveFailed)));
      }
    } on Object {
      if (mounted && current) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.fishingSaveFailed)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mediaOwnerContextProvider);
    final owner = access.ownerId;
    if (!current || owner == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final saved = ref.watch(fishingAutoEnabledProvider(owner));
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l,
    );
    final radii = l.fishingAutoRadii(
      format.distance(1000),
      format.distance(2000),
      format.distance(5000),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const ValueKey('fishing-auto-setting'),
          contentPadding: EdgeInsets.zero,
          title: ExplanationLabel(
            label: l.fishingAutoTitle,
            message: '${l.fishingAutoSettingBody}\n\n$radii',
          ),
          value: saved.value ?? false,
          onChanged: busy || saved.value == null ? null : change,
        ),

        if (saved.hasError) Text(l.fishingSaveFailed),
      ],
    );
  }
}
