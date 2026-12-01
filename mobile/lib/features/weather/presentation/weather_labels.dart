import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Sky groups of MET Norway symbol codes (e.g. `lightrainshowers_day`).
enum Sky { clear, partlyCloudy, cloudy, fog, rain, sleet, snow, thunder }

/// Null for codes it does not know: the screen then shows "No data".
Sky? skyOf(String? symbol) {
  if (symbol == null) {
    return null;
  }
  final base = symbol.split('_').first;
  return switch (base) {
    'clearsky' => Sky.clear,
    'fair' || 'partlycloudy' => Sky.partlyCloudy,
    'cloudy' => Sky.cloudy,
    'fog' => Sky.fog,
    _ when base.contains('thunder') => Sky.thunder,
    _ when base.contains('sleet') => Sky.sleet,
    _ when base.contains('snow') => Sky.snow,
    _ when base.contains('rain') => Sky.rain,
    _ => null,
  };
}

bool isNight(String? symbol) => symbol?.endsWith('_night') ?? false;

extension SkyLabels on Sky {
  String label(AppLocalizations l10n) => switch (this) {
    Sky.clear => l10n.skyClear,
    Sky.partlyCloudy => l10n.skyPartlyCloudy,
    Sky.cloudy => l10n.skyCloudy,
    Sky.fog => l10n.skyFog,
    Sky.rain => l10n.skyRain,
    Sky.sleet => l10n.skySleet,
    Sky.snow => l10n.skySnow,
    Sky.thunder => l10n.skyThunder,
  };

  IconData icon({required bool night}) => switch (this) {
    Sky.clear => night ? Icons.nightlight_round : Icons.wb_sunny_outlined,
    Sky.partlyCloudy => Icons.filter_drama_outlined,
    Sky.cloudy => Icons.cloud_outlined,
    Sky.fog => Icons.foggy,
    Sky.rain => Icons.umbrella_outlined,
    Sky.sleet => Icons.cloudy_snowing,
    Sky.snow => Icons.ac_unit,
    Sky.thunder => Icons.thunderstorm_outlined,
  };
}

extension MoonPhaseLabels on MoonPhase {
  String label(AppLocalizations l10n) => switch (this) {
    MoonPhase.newMoon => l10n.moonNew,
    MoonPhase.waxingCrescent => l10n.moonWaxingCrescent,
    MoonPhase.waxingGibbous => l10n.moonWaxingGibbous,
    MoonPhase.fullMoon => l10n.moonFull,
    MoonPhase.waningGibbous => l10n.moonWaningGibbous,
    MoonPhase.waningCrescent => l10n.moonWaningCrescent,
  };
}

extension PressureTrendLabels on PressureTrend {
  String label(AppLocalizations l10n) => switch (this) {
    PressureTrend.rising => l10n.pressureRising,
    PressureTrend.steady => l10n.pressureSteady,
    PressureTrend.falling => l10n.pressureFalling,
  };

  IconData get icon => switch (this) {
    PressureTrend.rising => Icons.trending_up,
    PressureTrend.steady => Icons.trending_flat,
    PressureTrend.falling => Icons.trending_down,
  };
}

/// Meteorological bearing: the direction the wind comes from, in degrees.
String windDirectionLabel(double degrees, AppLocalizations l10n) {
  final labels = [
    l10n.windNorth,
    l10n.windNorthEast,
    l10n.windEast,
    l10n.windSouthEast,
    l10n.windSouth,
    l10n.windSouthWest,
    l10n.windWest,
    l10n.windNorthWest,
  ];
  return labels[((degrees % 360) / 45).round() % 8];
}
