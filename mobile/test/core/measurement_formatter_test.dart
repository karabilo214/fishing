import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppLocalizations en;

  setUpAll(() async {
    en = await AppLocalizations.delegate.load(const Locale('en'));
  });

  MeasurementFormatter formatter([DisplayUnits units = const DisplayUnits()]) =>
      MeasurementFormatter(units: units, l10n: en);

  test('converts all SI dimensions to metric display units', () {
    final f = formatter();
    expect(f.length(12.34), '12.3\u00a0m');
    expect(f.distance(12340), '12.3\u00a0km');
    expect(f.area(12340000), '12.3\u00a0km²');
    expect(f.weight(1.25), '1.3\u00a0kg');
    expect(f.weight(0.125), '125\u00a0g');
    expect(f.temperature(273.15), '0\u00a0°C');
    expect(f.speed(3.25), '3.3\u00a0m/s');
    expect(f.pressure(101325), '1,013.3\u00a0hPa');
    expect(f.precipitation(0.0004), '0.4\u00a0mm');
  });

  test('converts all SI dimensions to imperial display units', () {
    final f = formatter(
      const DisplayUnits(
        length: 'ft',
        distance: 'mi',
        weight: 'lb',
        temperature: 'f',
        speed: 'mph',
        pressure: 'inhg',
      ),
    );
    expect(f.length(0.3048), '1\u00a0ft');
    expect(f.distance(1609.344), '1\u00a0mi');
    expect(f.area(1609.344 * 1609.344), '1\u00a0sq mi');
    expect(f.weight(0.45359237), '1\u00a0lb');
    expect(f.weight(0.028349523125), '1\u00a0oz');
    expect(f.temperature(273.15), '32\u00a0°F');
    expect(f.temperature(233.15), '-40\u00a0°F');
    expect(f.speed(0.44704), '1\u00a0mph');
    expect(f.pressure(101325, fractionDigits: 2), '29.92\u00a0inHg');
    expect(f.precipitation(0.0254), '1\u00a0in');
  });

  test('supports kilometres per hour, knots and millimetres of mercury', () {
    expect(
      formatter(const DisplayUnits(speed: 'km_h')).speed(10),
      '36\u00a0km/h',
    );
    expect(
      formatter(const DisplayUnits(speed: 'kn')).speed(1852 / 3600),
      '1\u00a0kn',
    );
    expect(
      formatter(const DisplayUnits(pressure: 'mmhg')).pressure(101325),
      '760\u00a0mmHg',
    );
  });

  for (final code in ['en', 'de', 'ru', 'uk']) {
    test('uses $code number formatting and translated units', () async {
      final l10n = await AppLocalizations.delegate.load(Locale(code));
      final f = MeasurementFormatter(units: const DisplayUnits(), l10n: l10n);
      final separator = code == 'en' ? '.' : ',';
      expect(f.length(1.25), '1${separator}3\u00a0${l10n.unitM}');
      expect(f.weight(0.125), '125\u00a0${l10n.unitG}');
      final grouped = switch (code) {
        'en' => '1,234.5',
        'de' => '1.234,5',
        _ => '1\u00a0234,5',
      };
      expect(f.distance(1234500), '$grouped\u00a0${l10n.unitKm}');
      expect(f.length(null), l10n.noData);
    });
  }

  test('never presents missing or non-finite measurements as zero', () {
    final f = formatter();
    for (final value in [
      null,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      for (final format in [
        f.length,
        f.distance,
        f.weight,
        f.temperature,
        f.speed,
        f.pressure,
      ]) {
        expect(format(value), en.noData);
      }
    }
    expect(f.length(0), '0\u00a0m');
    expect(f.temperature(273.149), '0\u00a0°C');
  });

  test(
    'supports explicit precision and rejects invalid precision and units',
    () {
      expect(formatter().length(1.2346, fractionDigits: 3), '1.235\u00a0m');
      expect(() => formatter().length(1, fractionDigits: -1), throwsRangeError);
      expect(() => formatter().length(1, fractionDigits: 7), throwsRangeError);
      expect(
        () => formatter(const DisplayUnits(length: 'yard')).length(1),
        throwsArgumentError,
      );
    },
  );
}
