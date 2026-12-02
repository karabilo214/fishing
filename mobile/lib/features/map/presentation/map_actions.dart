import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Independent camera actions: device location and the selected waterbody.
class MapActions extends StatelessWidget {
  const new({
    required this.locating,
    required this.onMyLocation,
    this.onReturnToSelection,
    super.key,
  });

  final bool locating;
  final VoidCallback onMyLocation;
  final VoidCallback? onReturnToSelection;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton(
          heroTag: 'my-location',
          tooltip: l10n.mapMyLocation,
          onPressed: locating ? null : onMyLocation,
          child: locating
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                )
              : const Icon(Icons.my_location),
        ),
        if (onReturnToSelection != null) ...[
          const SizedBox(height: 12),
          FloatingActionButton(
            heroTag: 'selected-waterbody',
            tooltip: l10n.mapReturnToWaterbody,
            onPressed: onReturnToSelection,
            child: const Icon(Icons.center_focus_strong),
          ),
        ],
      ],
    );
  }
}
