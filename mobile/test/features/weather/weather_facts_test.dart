import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_labels.dart';
import 'package:flutter_test/flutter_test.dart';

import 'weather_fixtures.dart';

void main() {
  test('rounds a position to the 0.01° grid before it leaves the device', () {
    final point = GridPoint.rounded(61.004999, 24.12567);
    expect(point, const GridPoint(61, 24.13));
  });

  test('reads the forecast in SI units and keeps missing values null', () {
    final f = ForecastFacts.fromJson(forecastData(change3h: null));
    expect(f.current!.airTemperatureK, closeTo(274.65, 1e-9));
    expect(f.current!.pressurePa, 102310);
    expect(f.attribution, 'Weather data from MET Norway');
    expect(f.pressureChange3hPa, isNull);
    expect(f.pressureTrend, isNull);
  });

  test('classifies the three-hour pressure change', () {
    PressureTrend? trend(double change) =>
        ForecastFacts.fromJson(forecastData(change3h: change)).pressureTrend;
    expect(trend(-250), PressureTrend.falling);
    expect(trend(99), PressureTrend.steady);
    expect(trend(-99), PressureTrend.steady);
    expect(trend(100), PressureTrend.rising);
  });

  test('reads astronomy and unknown moon phases as no data', () {
    final a = AstronomyFacts.fromJson(astronomyData('2026-11-30'));
    expect(a.moonPhase, MoonPhase.waningGibbous);
    expect(a.sunrise, DateTime.utc(2026, 11, 30, 7, 5, 39));
    expect(MoonPhase.fromCode('first_quarter'), isNull);
  });

  test('groups MET Norway symbols and leaves unknown codes empty', () {
    expect(skyOf('clearsky_night'), Sky.clear);
    expect(isNight('clearsky_night'), isTrue);
    expect(skyOf('fair_day'), Sky.partlyCloudy);
    expect(skyOf('lightrainshowers_polartwilight'), Sky.rain);
    expect(skyOf('heavysleetandthunder'), Sky.thunder);
    expect(skyOf('lightsnow'), Sky.snow);
    expect(skyOf('sleet'), Sky.sleet);
    expect(skyOf('volcano'), isNull);
    expect(skyOf(null), isNull);
  });

  test('marks the forecast stale after three hours', () {
    final fetched = DateTime(2026, 11, 30, 12);
    final facts = WeatherFacts(
      point: const GridPoint(61, 24),
      forecastFetchedAt: fetched,
    );
    expect(facts.isStale(fetched.add(const Duration(hours: 3))), isFalse);
    expect(
      facts.isStale(fetched.add(const Duration(hours: 3, minutes: 1))),
      isTrue,
    );
    expect(
      const WeatherFacts(point: GridPoint(61, 24)).isStale(fetched),
      isTrue,
    );
  });
}
