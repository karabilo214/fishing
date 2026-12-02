import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Provider text remains plain text; only these fixed attribution URLs open.
class TripPlaceCredits extends StatelessWidget {
  new({required TripPlace place, this.onOpen, super.key})
    : sourceId = place.sourceId,
      attribution = place.attribution;
  const new source({
    required this.sourceId,
    required this.attribution,
    this.onOpen,
    super.key,
  });
  final String? sourceId;
  final String? attribution;
  final Future<bool> Function(Uri)? onOpen;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (!const [
      'geoapify-geocoding-v1',
      'geoapify-routing-v1',
    ].contains(sourceId)) {
      return Text(attribution ?? '');
    }
    Future<void> open(String url) async {
      final uri = Uri.parse(url);
      var opened = false;
      try {
        opened = onOpen != null
            ? await onOpen!(uri)
            : await launchUrl(uri, mode: LaunchMode.externalApplication);
      } on Object {
        // A launch failure never includes source or private point data.
      }
      if (!opened && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.tripOpenLinkFailed)));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(attribution ?? ''),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => open('https://www.geoapify.com/'),
              child: Text(l.tripGeoapifyCredit),
            ),
            TextButton(
              onPressed: () => open('https://www.openstreetmap.org/copyright'),
              child: Text(l.tripOsmCredit),
            ),
          ],
        ),
      ],
    );
  }
}
