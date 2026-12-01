<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Infrastructure;

use App\Modules\Hydrology\Domain\DailyRadiation;
use App\Modules\Hydrology\Domain\ThermalForcing;
use App\Shared\Contracts\Providers\DataProvider;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use DateTimeImmutable;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory as Http;
use InvalidArgumentException;

/** Historical atmospheric forcing. This adapter does not measure water temperature. */
final readonly class NasaPower implements DataProvider
{
    public const string ID = 'nasa-power-thermal-forcing';

    public function __construct(private Http $http) {}

    public function id(): string
    {
        return self::ID;
    }

    /** @return array<string, ThermalForcing> */
    public function history(GeoPoint $at, DateTimeImmutable $target, float $timeout): array
    {
        try {
            $response = $this->http->acceptJson()->withUserAgent('FishTactix/1 water-temperature')
                ->timeout($timeout)->connectTimeout(min(5, $timeout))
                ->get('https://power.larc.nasa.gov/api/temporal/daily/point', [
                    'parameters' => 'T2M,T2M_MIN,T2M_MAX,RH2M,WS10M,PS',
                    'community' => 'RE', 'latitude' => $at->latitude, 'longitude' => $at->longitude,
                    'start' => $target->modify('-30 days')->format('Ymd'),
                    'end' => $target->modify('-8 days')->format('Ymd'),
                    'format' => 'JSON', 'time-standard' => 'UTC',
                ]);
        } catch (ConnectionException $e) {
            throw new ProviderUnavailable('Thermal forcing connection failed.', true, $e);
        }
        if (! $response->successful()) {
            throw new ProviderUnavailable('Thermal forcing unavailable.', $response->serverError());
        }
        if ($response->json('header.time_standard') !== 'UTC') {
            throw new ProviderUnavailable('Thermal forcing time standard mismatch.');
        }
        $units = ['T2M' => 'C', 'T2M_MIN' => 'C', 'T2M_MAX' => 'C', 'RH2M' => '%', 'WS10M' => 'm/s', 'PS' => 'kPa'];
        $series = [];
        foreach ($units as $field => $unit) {
            if ($response->json('parameters.' . $field . '.units') !== $unit) {
                throw new ProviderUnavailable('Thermal forcing unit mismatch.');
            }
            $values = $response->json('properties.parameter.' . $field);
            if (! is_array($values)) {
                throw new ProviderUnavailable('Thermal forcing series missing.');
            }
            $series[$field] = $values;
        }
        $fill = $response->json('header.fill_value');
        $out = [];
        foreach (array_keys($series['T2M']) as $key) {
            $date = (string) $key;
            if (preg_match('/^\d{8}$/D', $date) !== 1) {
                continue;
            }
            $values = [];
            foreach (array_keys($units) as $field) {
                $raw = $series[$field][$key] ?? null;
                if (! is_numeric($raw) || ! is_finite((float) $raw) || (is_numeric($fill) && (float) $raw === (float) $fill)) {
                    continue 2;
                }
                $values[$field] = (float) $raw;
            }
            try {
                $day = substr($date, 0, 4) . '-' . substr($date, 4, 2) . '-' . substr($date, 6, 2);
                [$sw, $lw] = DailyRadiation::estimate(new DateTimeImmutable($day), $at->latitude, $values['T2M'], $values['T2M_MIN'], $values['T2M_MAX'], $values['RH2M'] / 100);
                $out[$day] = new ThermalForcing(
                    $values['T2M'] + 273.15,
                    $values['RH2M'] / 100,
                    $values['WS10M'],
                    $values['PS'] * 1000,
                    $sw,
                    $lw,
                );
            } catch (InvalidArgumentException) {
                continue;
            }
        }

        return $out;
    }
}
