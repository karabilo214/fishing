<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;

/**
 * Combines the hourly forecasts of several providers into one series (spec §4).
 *
 * Hours are matched by exact UTC time; an hour only one provider has stays single-source.
 * Each value is the plain mean of the providers that know it; the wind direction is the
 * direction of the mean wind vector, so 350° and 10° give 0°, not 180°. The symbol is not
 * averaged: it comes from the first provider in registry order that has one. Where two or
 * more providers know a value, the spread (largest minus smallest; the largest angle between
 * directions) is kept so disagreement stays visible.
 */
final readonly class ForecastBlend
{
    /** Fields averaged arithmetically. */
    public const array MEAN_FIELDS = [
        'airTemperature', 'seaLevelPressure', 'windSpeed', 'windGust',
        'relativeHumidity', 'cloudCover', 'precipitationNextHour', 'thunderProbability',
    ];

    /**
     * @param list<WeatherHour> $hours
     * @param array<int, list<string>> $providers provider ids per hour timestamp
     * @param array<int, array<string, float>> $spread per hour timestamp: field => spread
     */
    public function __construct(public array $hours, public array $providers, public array $spread) {}

    /** @param list<ProviderForecast> $forecasts in registry order */
    public static function of(array $forecasts): self
    {
        /** @var array<int, non-empty-array<string, WeatherHour>> $byTime */
        $byTime = [];
        foreach ($forecasts as $forecast) {
            foreach ($forecast->hours as $hour) {
                $byTime[$hour->time->getTimestamp()][$forecast->provider] = $hour;
            }
        }
        ksort($byTime);
        $hours = [];
        $providers = [];
        $spread = [];
        foreach ($byTime as $time => $sources) {
            [$hour, $hourSpread] = self::blendHour(array_values($sources), new DateTimeImmutable('@' . $time));
            $hours[] = $hour;
            $providers[$time] = array_keys($sources);
            if ($hourSpread !== []) {
                $spread[$time] = $hourSpread;
            }
        }

        return new self($hours, $providers, $spread);
    }

    /**
     * @param non-empty-list<WeatherHour> $sources
     * @return array{0: WeatherHour, 1: array<string, float>}
     */
    private static function blendHour(array $sources, DateTimeImmutable $time): array
    {
        if (count($sources) === 1) {
            return [$sources[0], []];
        }
        $mean = [];
        $spread = [];
        foreach (self::MEAN_FIELDS as $field) {
            /** @var list<float> $known */
            $known = array_values(array_filter(array_map(static fn(WeatherHour $h): ?float => $h->{$field}, $sources), static fn(?float $v): bool => $v !== null));
            $mean[$field] = $known === [] ? null : array_sum($known) / count($known);
            if (count($known) > 1) {
                $spread[$field] = max($known) - min($known);
            }
        }
        [$direction, $directionSpread] = self::direction($sources);
        if ($directionSpread !== null) {
            $spread['windDirection'] = $directionSpread;
        }
        $symbol = null;
        foreach ($sources as $source) {
            if ($source->symbol !== null) {
                $symbol = $source->symbol;
                break;
            }
        }

        return [
            new WeatherHour(
                $time,
                $mean['airTemperature'],
                $mean['seaLevelPressure'],
                $mean['windSpeed'],
                $mean['windGust'],
                $direction,
                $mean['relativeHumidity'],
                $mean['cloudCover'],
                $mean['precipitationNextHour'],
                $mean['thunderProbability'],
                $symbol,
            ),
            $spread,
        ];
    }

    /**
     * Direction of the mean wind vector (each vector weighted by its speed when every source
     * gives one) and the largest angle between two directions.
     *
     * @param list<WeatherHour> $sources
     * @return array{0: float|null, 1: float|null}
     */
    private static function direction(array $sources): array
    {
        $known = array_values(array_filter($sources, static fn(WeatherHour $h): bool => $h->windDirection !== null));
        if ($known === []) {
            return [null, null];
        }
        $weighted = array_all($known, static fn(WeatherHour $h): bool => $h->windSpeed !== null && $h->windSpeed > 0);
        $u = 0.0;
        $v = 0.0;
        foreach ($known as $hour) {
            $weight = $weighted ? (float) $hour->windSpeed : 1.0;
            $radians = deg2rad((float) $hour->windDirection);
            $u += $weight * sin($radians);
            $v += $weight * cos($radians);
        }
        $direction = abs($u) < 1e-9 && abs($v) < 1e-9 ? null : fmod(rad2deg(atan2($u, $v)) + 360.0, 360.0);
        $largest = null;
        $count = count($known);
        for ($i = 0; $i < $count; $i++) {
            for ($j = $i + 1; $j < $count; $j++) {
                $angle = abs((float) $known[$i]->windDirection - (float) $known[$j]->windDirection);
                $angle = min($angle, 360.0 - $angle);
                $largest = max($largest ?? 0.0, $angle);
            }
        }

        return [$direction, $largest];
    }
}
