import 'dart:math' as math;

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';

/// Converts SI values only at presentation time. Input names state the units
/// explicitly: temperature is in kelvins, pressure in pascals.
class MeasurementFormatter {
  const new({required this.units, required this.l10n});

  final DisplayUnits units;
  final AppLocalizations l10n;

  static const _metersPerFoot = 0.3048;
  static const _metersPerMile = 1609.344;
  static const _kilogramsPerPound = 0.45359237;
  // Conventional mercury units at 0 °C (NIST SP 811, Appendix B.9).
  static const _pascalsPerMmhg = 133.3224;
  static const _pascalsPerInhg = 3386.389;

  String length(double? meters, {int fractionDigits = 1}) =>
      _format(meters, switch (units.length) {
        'm' => (1, l10n.unitM),
        'ft' => (1 / _metersPerFoot, l10n.unitFt),
        _ => throw ArgumentError.value(units.length, 'length'),
      }, fractionDigits);

  String distance(double? meters, {int fractionDigits = 1}) =>
      _format(meters, switch (units.distance) {
        'km' => (0.001, l10n.unitKm),
        'mi' => (1 / _metersPerMile, l10n.unitMi),
        _ => throw ArgumentError.value(units.distance, 'distance'),
      }, fractionDigits);

  /// Areas follow the distance unit: km² or square miles.
  String area(double? squareMeters, {int fractionDigits = 1}) =>
      _format(squareMeters, switch (units.distance) {
        'km' => (1e-6, l10n.unitKm2),
        'mi' => (1 / (_metersPerMile * _metersPerMile), l10n.unitMi2),
        _ => throw ArgumentError.value(units.distance, 'distance'),
      }, fractionDigits);

  String weight(double? kilograms, {int fractionDigits = 1}) {
    final small =
        kilograms != null &&
        kilograms.abs() < (units.weight == 'lb' ? _kilogramsPerPound : 1);
    return _format(kilograms, switch (units.weight) {
      'kg' => small ? (1000, l10n.unitG) : (1, l10n.unitKg),
      'lb' =>
        small
            ? (16 / _kilogramsPerPound, l10n.unitOz)
            : (1 / _kilogramsPerPound, l10n.unitLb),
      _ => throw ArgumentError.value(units.weight, 'weight'),
    }, fractionDigits);
  }

  String temperature(double? kelvins, {int fractionDigits = 1}) {
    final celsius = kelvins == null ? null : kelvins - 273.15;
    return switch (units.temperature) {
      'c' => _format(celsius, (1, l10n.unitC), fractionDigits),
      'f' => _format(celsius == null ? null : celsius * 9 / 5 + 32, (
        1,
        l10n.unitF,
      ), fractionDigits),
      _ => throw ArgumentError.value(units.temperature, 'temperature'),
    };
  }

  String speed(double? metersPerSecond, {int fractionDigits = 1}) =>
      _format(metersPerSecond, switch (units.speed) {
        'm_s' => (1, l10n.unitMs),
        'km_h' => (3.6, l10n.unitKmh),
        'mph' => (3600 / _metersPerMile, l10n.unitMph),
        'kn' => (3600 / 1852, l10n.unitKn),
        _ => throw ArgumentError.value(units.speed, 'speed'),
      }, fractionDigits);

  /// Precipitation follows the length unit: millimetres or inches.
  String precipitation(double? meters, {int fractionDigits = 1}) =>
      _format(meters, switch (units.length) {
        'm' => (1000, l10n.unitMm),
        'ft' => (1 / 0.0254, l10n.unitIn),
        _ => throw ArgumentError.value(units.length, 'length'),
      }, fractionDigits);

  String pressure(double? pascals, {int fractionDigits = 1}) =>
      _format(pascals, switch (units.pressure) {
        'hpa' => (0.01, l10n.unitHpa),
        'mmhg' => (1 / _pascalsPerMmhg, l10n.unitMmhg),
        'inhg' => (1 / _pascalsPerInhg, l10n.unitInhg),
        _ => throw ArgumentError.value(units.pressure, 'pressure'),
      }, fractionDigits);

  String _format(double? value, (num, String) unit, int fractionDigits) {
    RangeError.checkValueInInterval(fractionDigits, 0, 6, 'fractionDigits');
    if (value == null || !value.isFinite) {
      return l10n.noData;
    }
    final converted = value * unit.$1;
    if (!converted.isFinite) {
      return l10n.noData;
    }
    // Rounding must never show a negative zero.
    final roundedZero = converted.abs() < math.pow(10, -fractionDigits) / 2;
    final format = NumberFormat.decimalPatternDigits(
      locale: l10n.localeName,
      decimalDigits: fractionDigits,
    )..minimumFractionDigits = 0;
    return '${format.format(roundedZero ? 0 : converted)}\u00a0${unit.$2}';
  }
}
