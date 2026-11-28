import 'package:fishtactix/l10n/generated/app_localizations.dart';

/// Localised labels for the profile codes used by the API.
abstract final class ProfileLabels {
  static Map<String, String> experience(AppLocalizations l) => {
    'beginner': l.experienceBeginner,
    'amateur': l.experienceAmateur,
    'experienced': l.experienceExperienced,
    'professional': l.experienceProfessional,
  };

  static Map<String, String> fishingFrom(AppLocalizations l) => {
    'shore': l.fishingFromShore,
    'boat': l.fishingFromBoat,
    'both': l.fishingFromBoth,
  };

  static Map<String, String> methods(AppLocalizations l) => {
    'spinning': l.methodSpinning,
    'float': l.methodFloat,
    'feeder': l.methodFeeder,
    'fly': l.methodFly,
    'carp': l.methodCarp,
    'trolling': l.methodTrolling,
    'ice': l.methodIce,
    'sea': l.methodSea,
  };

  /// Unit kind => (title, value code => label).
  static Map<String, (String, Map<String, String>)> units(
    AppLocalizations l,
  ) => {
    'length': (l.unitLength, {'m': l.unitM, 'ft': l.unitFt}),
    'distance': (l.unitDistance, {'km': l.unitKm, 'mi': l.unitMi}),
    'weight': (l.unitWeight, {'kg': l.unitKg, 'lb': l.unitLb}),
    'temperature': (l.unitTemperature, {'c': l.unitC, 'f': l.unitF}),
    'speed': (
      l.unitSpeed,
      {'m_s': l.unitMs, 'km_h': l.unitKmh, 'mph': l.unitMph, 'kn': l.unitKn},
    ),
    'pressure': (
      l.unitPressure,
      {'hpa': l.unitHpa, 'mmhg': l.unitMmhg, 'inhg': l.unitInhg},
    ),
  };
}
