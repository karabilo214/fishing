import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class SpeciesSourceLink extends StatelessWidget {
  const new({required this.url, required this.label, this.launch, super.key});
  final String url;
  final String label;
  final Future<bool> Function(Uri uri)? launch;
  Future<void> open(BuildContext context) async {
    try {
      final uri = speciesSourceUrl(url)!;
      final success =
          await (launch?.call(uri) ??
              launchUrl(uri, mode: LaunchMode.externalApplication));
      if (!success) throw const FormatException('Source link unavailable.');
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).speciesLinkError),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      TextButton(onPressed: () => open(context), child: Text(label));
}
