import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/favorites/domain/favorite_waterbody.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The owner's favourite waterbodies; picking one returns it to the map.
class FavoritesSheet extends ConsumerWidget {
  const new({required this.ownerId, super.key});

  final String ownerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final favorites = ref.watch(favoritesProvider(ownerId)).value ?? const [];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.favoritesTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            if (favorites.isEmpty)
              Text(l10n.favoritesEmpty, style: theme.textTheme.bodyMedium)
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final f in favorites)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.star, color: Colors.amber.shade700),
                        title: Text(
                          f.localizedName(l10n.localeName) ??
                              l10n.mapUnnamedWaterbody,
                        ),
                        subtitle: Text(
                          l10n.favoriteAdded(
                            DateFormat.yMMMd(locale)
                                .format(f.addedAt.toLocal()),
                          ),
                        ),
                        enabled: f.latitude != null && f.longitude != null,
                        onTap: () =>
                            Navigator.of(context).pop<FavoriteWaterbody>(f),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
