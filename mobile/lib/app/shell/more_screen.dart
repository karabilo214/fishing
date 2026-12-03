import 'package:fishtactix/app/router.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// "More": the sections of §6 that do not fit on the navigation bar.
class MoreScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    Widget item(IconData icon, String title, String route) => ListTile(
      minTileHeight: 56,
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(route),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.navMore)),
      body: ListView(
        children: [
          item(
            Icons.add_photo_alternate_outlined,
            l10n.mediaTitle,
            AppRoutes.media,
          ),
          item(Icons.route_outlined, l10n.tripTitle, AppRoutes.trips),
          item(Icons.set_meal_outlined, l10n.speciesTitle, AppRoutes.species),
          item(
            Icons.photo_camera_outlined,
            l10n.fishRecognitionTitle,
            AppRoutes.fishRecognition,
          ),
          item(Icons.person_outline, l10n.profileTitle, AppRoutes.profile),
          item(Icons.info_outline, l10n.sourcesTitle, AppRoutes.sources),
          item(
            Icons.emoji_events_outlined,
            l10n.hallOfFameTitle,
            AppRoutes.hallOfFame,
          ),
          item(
            Icons.photo_library_outlined,
            l10n.galleryTitle,
            AppRoutes.gallery,
          ),
        ],
      ),
    );
  }
}
