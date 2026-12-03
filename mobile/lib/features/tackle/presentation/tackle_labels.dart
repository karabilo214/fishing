import 'package:fishtactix/features/tackle/domain/tackle_category_catalog.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';

String tackleCategoryLabel(
  AppLocalizations l,
  TackleCategory category, [
  TackleCategoryCatalog? catalog,
]) =>
    catalog?.label(category, l.localeName) ??
    switch (category) {
      TackleCategory.rods => l.tackleRods,
      TackleCategory.reels => l.tackleReels,
      TackleCategory.lines => l.tackleLines,
      TackleCategory.lures => l.tackleLures,
      TackleCategory.hooks => l.tackleHooks,
      TackleCategory.rigs => l.tackleRigs,
      TackleCategory.other => l.tackleOther,
    };

String tackleFieldLabel(AppLocalizations l, String field) => switch (field) {
  'category' => l.tackleCategory,
  'name' => l.tackleName,
  'type' => l.tackleType,
  'color' => l.tackleColor,
  'length_m' => l.tackleLength,
  'weight_kg' => l.tackleWeight,
  'size' => l.tackleSize,
  'material' => l.tackleMaterial,
  'manufacturer' => l.tackleManufacturer,
  'model' => l.tackleModel,
  _ => l.noData,
};
