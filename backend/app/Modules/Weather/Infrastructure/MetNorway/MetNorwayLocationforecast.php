<?php

declare(strict_types=1);

namespace App\Modules\Weather\Infrastructure\MetNorway;

use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherHour;
use App\Modules\Weather\Domain\WeatherProvider;
use App\Modules\Weather\Domain\WeatherUnavailable;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Contracts\Cache\LockProvider;
use Illuminate\Contracts\Cache\LockTimeoutException;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory as Http;
use Throwable;

/**
 * MET Norway Locationforecast 2.0 (CC BY 4.0, commercial use allowed).
 *
 * Terms of service: an identifying User-Agent is mandatory; responses are cached until
 * their Expires header and refreshed with If-Modified-Since. The provider stays disabled
 * until the operator configures the User-Agent after a person in authority has accepted
 * the terms (https://api.met.no/doc/TermsOfService).
 */
final readonly class MetNorwayLocationforecast implements WeatherProvider
{
    public const string ID = 'met-norway-locationforecast-2.0';

    private const string URL = 'https://api.met.no/weatherapi/locationforecast/2.0/complete';

    public function __construct(private Http $http, private Cache $cache, private ?string $userAgent) {}

    public function id(): string
    {
        return self::ID;
    }

    public function enabled(): bool
    {
        return $this->userAgent !== null && trim($this->userAgent) !== '';
    }

    public function forecast(Coordinates $at, float $timeoutSeconds = 10.0): ProviderForecast
    {
        if (! $this->enabled()) {
            throw new WeatherUnavailable('MET Norway is not configured.');
        }
        $key = 'weather:met:' . $at->key();
        $fresh = $this->fresh($key);
        if ($fresh !== null) {
            return $fresh;
        }
        // Concurrent requests for the same cell wait for one call instead of all hitting MET.
        $store = $this->cache->getStore();
        if (! $store instanceof LockProvider) {
            return $this->fetch($key, $at, $timeoutSeconds);
        }
        $lock = $store->lock($key . ':lock', (int) ceil($timeoutSeconds) + 5);
        try {
            $lock->block((int) ceil($timeoutSeconds));
        } catch (LockTimeoutException) {
            return $this->fetch($key, $at, $timeoutSeconds);
        }
        try {
            return $this->fresh($key) ?? $this->fetch($key, $at, $timeoutSeconds);
        } finally {
            $lock->release();
        }
    }

    private function fresh(string $key): ?ProviderForecast
    {
        /** @var array{body: string, last_modified: ?string, expires: ?int}|null $cached */
        $cached = $this->cache->get($key);
        if ($cached !== null && $cached['expires'] !== null && $cached['expires'] > CarbonImmutable::now()->getTimestamp()) {
            return $this->parse($cached['body'], $cached['expires']);
        }

        return null;
    }

    private function fetch(string $key, Coordinates $at, float $timeoutSeconds): ProviderForecast
    {
        /** @var array{body: string, last_modified: ?string, expires: ?int}|null $cached */
        $cached = $this->cache->get($key);
        $now = CarbonImmutable::now()->getTimestamp();
        $headers = ['User-Agent' => (string) $this->userAgent, 'Accept' => 'application/json'];
        if ($cached !== null && $cached['last_modified'] !== null) {
            $headers['If-Modified-Since'] = $cached['last_modified'];
        }
        try {
            $response = $this->http->withHeaders($headers)->timeout($timeoutSeconds)->get(self::URL, [
                'lat' => sprintf('%.2f', $at->latitude),
                'lon' => sprintf('%.2f', $at->longitude),
            ]);
        } catch (ConnectionException $error) {
            throw new WeatherUnavailable('MET Norway request failed.', true, $error);
        }
        if ($response->status() === 304 && $cached !== null) {
            $body = $cached['body'];
            $lastModified = $cached['last_modified'];
        } elseif ($response->successful()) {
            $body = $response->body();
            $lastModified = $response->header('Last-Modified') ?: null;
        } else {
            // 5xx and 429 may pass; other statuses (e.g. 403 for a bad User-Agent) will not.
            $retryable = $response->serverError() || $response->status() === 429;
            throw new WeatherUnavailable('MET Norway responded with status ' . $response->status() . '.', $retryable);
        }
        $expiresHeader = $response->header('Expires');
        $expires = $expiresHeader !== '' ? strtotime($expiresHeader) : false;
        $expires = $expires === false ? $now + 1800 : $expires;
        $forecast = $this->parse($body, $expires);
        $this->cache->put($key, ['body' => $body, 'last_modified' => $lastModified, 'expires' => $expires], 86400);

        return $forecast;
    }

    private function parse(string $body, int $expires): ProviderForecast
    {
        try {
            /** @var array{properties: array{meta: array{updated_at: string}, timeseries: list<array{time: string, data: array<string, mixed>}>}} $json */
            $json = json_decode($body, true, 32, JSON_THROW_ON_ERROR);
            $utc = new DateTimeZone('UTC');
            $hours = [];
            foreach ($json['properties']['timeseries'] as $entry) {
                $data = $entry['data'];
                $instantBlock = $data['instant'] ?? [];
                /** @var array<string, int|float> $instant */
                $instant = is_array($instantBlock) && is_array($instantBlock['details'] ?? null) ? $instantBlock['details'] : [];
                /** @var array{summary?: array{symbol_code?: string}, details?: array<string, int|float>} $next */
                $next = $data['next_1_hours'] ?? [];
                $hours[] = new WeatherHour(
                    new DateTimeImmutable($entry['time'])->setTimezone($utc),
                    self::scaled($instant, 'air_temperature', 1.0, 273.15),
                    self::scaled($instant, 'air_pressure_at_sea_level', 100.0),
                    self::scaled($instant, 'wind_speed', 1.0),
                    self::scaled($instant, 'wind_speed_of_gust', 1.0),
                    self::scaled($instant, 'wind_from_direction', 1.0),
                    self::scaled($instant, 'relative_humidity', 0.01),
                    self::scaled($instant, 'cloud_area_fraction', 0.01),
                    self::scaled($next['details'] ?? [], 'precipitation_amount', 0.001),
                    self::scaled($next['details'] ?? [], 'probability_of_thunder', 0.01),
                    $next['summary']['symbol_code'] ?? null,
                );
            }
            usort($hours, static fn(WeatherHour $a, WeatherHour $b): int => $a->time <=> $b->time);

            return new ProviderForecast(
                self::ID,
                'CC BY 4.0',
                'Weather data from MET Norway',
                new DateTimeImmutable($json['properties']['meta']['updated_at'])->setTimezone($utc),
                new DateTimeImmutable('@' . $expires),
                $hours,
            );
        } catch (Throwable $error) {
            throw new WeatherUnavailable('MET Norway response could not be parsed.', false, $error);
        }
    }

    /** @param array<string, mixed> $values */
    private static function scaled(array $values, string $key, float $factor, float $offset = 0.0): ?float
    {
        $value = $values[$key] ?? null;
        if (! is_int($value) && ! is_float($value)) {
            return null;
        }

        return (float) $value * $factor + $offset;
    }
}
