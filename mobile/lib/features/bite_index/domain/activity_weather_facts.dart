import 'package:fishtactix/features/weather/domain/weather_facts.dart';

/// Exact forecast hour in SI units; absent data remains unknown.
Map<String, Object?> activityWeatherFacts(
  ForecastFacts? forecast,
  DateTime target,
) {
  if (forecast == null ||
      (target.difference(forecast.updatedAt) > const Duration(hours: 24) ||
          forecast.updatedAt.isAfter(target.add(const Duration(minutes: 5))))) {
    return const {};
  }
  WeatherNow? hour;
  for (final item in forecast.hours) {
    if (!target.isBefore(item.time) &&
        target.isBefore(item.time.add(const Duration(hours: 1)))) {
      hour = item;
      break;
    }
  }
  final current = forecast.current;
  if (hour == null &&
      current != null &&
      !target.isBefore(current.time) &&
      target.isBefore(current.time.add(const Duration(hours: 1)))) {
    hour = current;
  }
  if (hour == null) return const {};
  final changes = current?.time == hour.time
      ? {...forecast.pressureChangesPa, 3: ?forecast.pressureChange3hPa}
      : const <int, double>{};
  return {
    if (hour.airTemperatureK != null) 'air_temperature': hour.airTemperatureK,
    if (hour.windGust != null) 'wind_gust': hour.windGust,
    if (hour.windDirectionDeg != null)
      'wind_direction_deg': hour.windDirectionDeg,
    if (hour.cloudCover != null) 'cloud_cover': hour.cloudCover,
    if (hour.thunderProbability != null)
      'thunder_probability': hour.thunderProbability,
    for (final entry in changes.entries)
      'pressure_change_${entry.key}h': entry.value,
    if (hour.pressurePa != null) 'sea_level_pressure': hour.pressurePa,
    if (hour.windSpeed != null) 'wind_speed': hour.windSpeed,
    if (hour.relativeHumidity != null)
      'relative_humidity': hour.relativeHumidity,
    if (hour.precipitationM != null) 'precipitation': hour.precipitationM,
  };
}

Map<String, Object?> activityWeatherProvenance(
  ForecastFacts? forecast,
  DateTime target,
) => {
  for (final field in activityWeatherFacts(forecast, target).keys)
    field: {
      'source': 'weather_forecast',
      'attribution': forecast!.attribution,
      'updated_at': forecast.updatedAt.toUtc().toIso8601String(),
      'valid_at': target.toUtc().toIso8601String(),
      'unit':
          const {
            'sea_level_pressure': 'Pa',
            'wind_speed': 'm/s',
            'relative_humidity': '1',
            'precipitation': 'm',
            'air_temperature': 'K',
            'wind_gust': 'm/s',
            'wind_direction_deg': 'deg',
            'cloud_cover': '1',
            'thunder_probability': '1',
          }[field] ??
          'Pa',
    },
};
