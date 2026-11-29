import 'package:fishtactix/core/db/app_database.dart';

/// Display codes match the server preferences; values stay in SI units.
class DisplayUnits {
  const new({
    this.length = 'm',
    this.distance = 'km',
    this.weight = 'kg',
    this.temperature = 'c',
    this.speed = 'm_s',
    this.pressure = 'hpa',
  });

  factory fromPreference(Preference row) => DisplayUnits(
    length: row.lengthUnit,
    distance: row.distanceUnit,
    weight: row.weightUnit,
    temperature: row.temperatureUnit,
    speed: row.speedUnit,
    pressure: row.pressureUnit,
  );

  final String length;
  final String distance;
  final String weight;
  final String temperature;
  final String speed;
  final String pressure;
}
