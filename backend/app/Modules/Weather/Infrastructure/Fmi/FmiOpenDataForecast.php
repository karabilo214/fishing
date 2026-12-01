<?php

declare(strict_types=1);

namespace App\Modules\Weather\Infrastructure\Fmi;

use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherHour;
use App\Modules\Weather\Domain\WeatherProvider;
use App\Modules\Weather\Domain\WeatherUnavailable;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory as Http;
use SimpleXMLElement;
use Throwable;

/**
 * Finnish Meteorological Institute open data, edited point forecast for Scandinavia
 * (CC BY 4.0, commercial use allowed, no key).
 *
 * The forecast is edited by FMI forecasters on top of several models, so it is a second
 * opinion next to MET Norway rather than a copy of it. It covers the Nordic and Baltic
 * countries, Belarus and north-west Russia (registry coverage); the first ~72 hours, hourly.
 * Precipitation is reported for the hour ending at a time and is moved to the hour starting
 * one hour earlier, to match "next hour" of the other providers.
 */
final readonly class FmiOpenDataForecast implements WeatherProvider
{
    public const string ID = 'fmi-open-data-forecast';

    private const string URL = 'https://opendata.fmi.fi/wfs';

    private const string QUERY = 'fmi::forecast::edited::weather::scandinavia::point::simple';

    private const string PARAMETERS = 'Temperature,Pressure,WindSpeedMS,WindDirection,HourlyMaximumGust,Humidity,TotalCloudCover,Precipitation1h,ProbabilityThunderstorm';

    /** The edited forecast is refreshed several times a day; half an hour keeps it current. */
    private const int CACHE_SECONDS = 1800;

    public function __construct(private Http $http, private Cache $cache, private bool $enabled) {}

    public function id(): string
    {
        return self::ID;
    }

    public function enabled(): bool
    {
        return $this->enabled;
    }

    public function forecast(Coordinates $at, float $timeoutSeconds = 10.0): ProviderForecast
    {
        if (! $this->enabled) {
            throw new WeatherUnavailable('FMI open data is disabled.');
        }
        $key = 'weather:fmi:' . $at->key();
        /** @var string|null $cached */
        $cached = $this->cache->get($key);
        if ($cached !== null) {
            return $this->parse($cached);
        }
        $start = CarbonImmutable::now('UTC')->startOfHour();
        try {
            $response = $this->http->timeout($timeoutSeconds)->get(self::URL, [
                'service' => 'WFS',
                'version' => '2.0.0',
                'request' => 'getFeature',
                'storedquery_id' => self::QUERY,
                'latlon' => sprintf('%.2f,%.2f', $at->latitude, $at->longitude),
                'parameters' => self::PARAMETERS,
                'timestep' => 60,
                'starttime' => $start->format('Y-m-d\TH:i:s\Z'),
            ]);
        } catch (ConnectionException $error) {
            throw new WeatherUnavailable('FMI request failed.', true, $error);
        }
        if (! $response->successful()) {
            // 400 means the point is outside the forecast area or the query is wrong: no retry.
            $retryable = $response->serverError() || $response->status() === 429;
            throw new WeatherUnavailable('FMI responded with status ' . $response->status() . '.', $retryable);
        }
        $body = $response->body();
        $forecast = $this->parse($body);
        $this->cache->put($key, $body, self::CACHE_SECONDS);

        return $forecast;
    }

    private function parse(string $body): ProviderForecast
    {
        try {
            $xml = new SimpleXMLElement($body);
            $utc = new DateTimeZone('UTC');
            /** @var array<int, array<string, float|null>> $values */
            $values = [];
            foreach ($xml->children('wfs', true)->member as $member) {
                $element = $member->children('BsWfs', true)->BsWfsElement;
                $time = new DateTimeImmutable((string) $element->Time)->getTimestamp();
                $raw = trim((string) $element->ParameterValue);
                $values[$time][(string) $element->ParameterName] = $raw === '' || strcasecmp($raw, 'NaN') === 0 ? null : (float) $raw;
            }
            if ($values === []) {
                throw new WeatherUnavailable('FMI returned no forecast hours.');
            }
            ksort($values);
            $hours = [];
            foreach ($values as $time => $v) {
                $precipitation = $values[$time + 3600]['Precipitation1h'] ?? null;
                $hours[] = new WeatherHour(
                    new DateTimeImmutable('@' . $time)->setTimezone($utc),
                    self::scaled($v['Temperature'] ?? null, 1.0, 273.15),
                    self::scaled($v['Pressure'] ?? null, 100.0),
                    self::scaled($v['WindSpeedMS'] ?? null, 1.0),
                    self::scaled($v['HourlyMaximumGust'] ?? null, 1.0),
                    self::scaled($v['WindDirection'] ?? null, 1.0),
                    self::scaled($v['Humidity'] ?? null, 0.01),
                    self::scaled($v['TotalCloudCover'] ?? null, 0.01),
                    self::scaled($precipitation, 0.001),
                    self::scaled($v['ProbabilityThunderstorm'] ?? null, 0.01),
                    null,
                );
            }
            $stamp = (string) ($xml->attributes()['timeStamp'] ?? '');

            return new ProviderForecast(
                self::ID,
                'CC BY 4.0',
                'Weather data from the Finnish Meteorological Institute',
                // The simple format has no model time; the retrieval time is the honest stand-in.
                $stamp === '' ? CarbonImmutable::now('UTC')->toDateTimeImmutable() : new DateTimeImmutable($stamp)->setTimezone($utc),
                null,
                $hours,
            );
        } catch (WeatherUnavailable $error) {
            throw $error;
        } catch (Throwable $error) {
            throw new WeatherUnavailable('FMI response could not be parsed.', false, $error);
        }
    }

    private static function scaled(?float $value, float $factor, float $offset = 0.0): ?float
    {
        return $value === null ? null : $value * $factor + $offset;
    }
}
