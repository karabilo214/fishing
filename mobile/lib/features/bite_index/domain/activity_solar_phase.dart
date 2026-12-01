import 'dart:math' as math;

/// NOAA solar geometry; civil twilight is a derived phase, not a measurement.
String activitySolarPhase(DateTime moment, double latitude, double longitude) {
  double rad(double v) => v * math.pi / 180;
  final utc = moment.toUtc();
  final jd = utc.millisecondsSinceEpoch / 86400000 + 2440587.5;
  final t = (jd - 2451545) / 36525;
  final l = (280.46646 + t * (36000.76983 + t * 0.0003032)) % 360;
  final anomaly = rad(357.52911 + t * (35999.05029 - 0.0001537 * t));
  final eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t);
  final center =
      math.sin(anomaly) * (1.914602 - t * (0.004817 + 0.000014 * t)) +
      math.sin(2 * anomaly) * (0.019993 - 0.000101 * t) +
      math.sin(3 * anomaly) * 0.000289;
  final omega = rad(125.04 - 1934.136 * t);
  final apparent = rad(l + center - 0.00569 - 0.00478 * math.sin(omega));
  final obliquity = rad(
    23 +
        (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) /
            60 +
        0.00256 * math.cos(omega),
  );
  final declination = math.asin(math.sin(obliquity) * math.sin(apparent));
  final y = math.pow(math.tan(obliquity / 2), 2);
  final l0 = rad(l);
  final equation =
      4 *
      180 /
      math.pi *
      (y * math.sin(2 * l0) -
          2 * eccentricity * math.sin(anomaly) +
          4 * eccentricity * y * math.sin(anomaly) * math.cos(2 * l0) -
          0.5 * y * y * math.sin(4 * l0) -
          1.25 * eccentricity * eccentricity * math.sin(2 * anomaly));
  final solarMinutes =
      (utc.hour * 60 +
          utc.minute +
          utc.second / 60 +
          equation +
          4 * longitude) %
      1440;
  final hourAngle = rad(solarMinutes / 4 - 180);
  final lat = rad(latitude);
  final cosine =
      math.sin(lat) * math.sin(declination) +
      math.cos(lat) * math.cos(declination) * math.cos(hourAngle);
  final elevation = 90 - math.acos(cosine.clamp(-1, 1)) * 180 / math.pi;
  if (elevation >= -0.833) return 'day';
  if (elevation >= -6) return solarMinutes < 720 ? 'dawn' : 'dusk';
  return 'night';
}
