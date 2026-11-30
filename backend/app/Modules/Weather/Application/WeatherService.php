<?php

declare(strict_types=1);

namespace App\Modules\Weather\Application;

use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\Forecast;
use App\Modules\Weather\Domain\PressureTendency;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherErrorCode;
use App\Modules\Weather\Domain\WeatherHour;
use App\Modules\Weather\Domain\WeatherProvider;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use Illuminate\Contracts\Cache\Repository as Cache;

/**
 * Normalised forecast with pressure dynamics.
 *
 * Providers are chosen and guarded by the provider registry (fallback, circuit breaker,
 * retries, journal). Hours already in the past are kept for up to 48 h
 * from earlier forecasts of the same place, so pressure changes over 3–48 h can be shown;
 * such hours are labelled as earlier forecasts, not observations.
 */
final readonly class WeatherService
{
    private const int HISTORY_SECONDS = 48 * 3600;

    /** @param list<WeatherProvider> $providers adapters; the provider registry decides the order */
    public function __construct(private array $providers, private ProviderCalls $calls, private Cache $cache) {}

    public function forecast(Coordinates $at, ?DateTimeImmutable $now = null): Forecast
    {
        $now ??= CarbonImmutable::now()->toDateTimeImmutable();
        $adapters = [];
        foreach ($this->providers as $provider) {
            if ($provider->enabled()) {
                $adapters[$provider->id()] = $provider;
            }
        }
        if ($adapters === []) {
            throw WeatherErrorCode::NotConfigured->exception();
        }
        try {
            $forecast = $this->calls->call(
                ProviderKind::Weather,
                new GeoPoint($at->latitude, $at->longitude),
                'forecast',
                static fn(ProviderDefinition $p): ProviderForecast => $adapters[$p->id]->forecast($at, $p->timeoutSeconds),
                array_keys($adapters),
            )->value;
        } catch (ProviderUnavailable) {
            throw WeatherErrorCode::ProviderUnavailable->exception();
        }
        $hours = $this->withHistory($at, $forecast, $now);
        $currentHour = $now->setTime((int) $now->format('H'), 0);
        $current = null;
        foreach ($hours as $hour) {
            if ($hour->time <= $currentHour) {
                $current = $hour;
            }
        }

        return new Forecast(
            $at,
            $forecast,
            $current,
            $current === null ? null : PressureTendency::at($hours, $current->time),
            $hours,
            $currentHour,
        );
    }

    /** @return list<WeatherHour> */
    private function withHistory(Coordinates $at, ProviderForecast $forecast, DateTimeImmutable $now): array
    {
        $key = 'weather:history:' . $forecast->provider . ':' . $at->key();
        /** @var array<int, WeatherHour> $series */
        $series = $this->cache->get($key, []);
        $cutoff = $now->getTimestamp() - self::HISTORY_SECONDS;
        foreach ($forecast->hours as $hour) {
            $series[$hour->time->getTimestamp()] = $hour;
        }
        $series = array_filter($series, static fn(WeatherHour $h): bool => $h->time->getTimestamp() >= $cutoff);
        ksort($series);
        $this->cache->put($key, $series, self::HISTORY_SECONDS + 3600);

        return array_values($series);
    }
}
