import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class FishingSessionEntry extends ConsumerWidget {
  const new({this.initialInput, super.key});
  final FishingStartInput? initialInput;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = ref.watch(fishingOwnerProvider);
    if (owner == null) return const SizedBox.shrink();
    final active = ref.watch(activeFishingSessionProvider(owner)).value;
    final l = AppLocalizations.of(context);
    return FilledButton.icon(
      key: const ValueKey('fishing-entry'),
      icon: const Icon(Icons.phishing),
      label: Text(active == null ? l.fishingStart : l.fishingResume),
      onPressed: () {
        if (initialInput == null) {
          context.go('/fishing');
          return;
        }
        Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => FishingPhotoScreen(initialInput: initialInput),
          ),
        );
      },
    );
  }
}
