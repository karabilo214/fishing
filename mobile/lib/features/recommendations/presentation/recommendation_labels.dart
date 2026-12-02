import 'package:fishtactix/l10n/generated/app_localizations.dart';

String recommendationGap(AppLocalizations l10n, String field) =>
    switch (field) {
      'weather' || 'astronomy' || 'weather_alerts' => l10n.recWeather,
      'regulations' || 'accessibility' => l10n.recRules,
      'route' => l10n.recRoute,
      'depths' => l10n.recDepths,
      'species' => l10n.recSpecies,
      'profile' => l10n.recProfile,
      'history' || 'tackle' => l10n.recHistory,
      _ => l10n.recOtherData,
    };
