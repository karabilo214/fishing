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
use App\Modules\Weather\Domain\WeatherUnavailable;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use Illuminate\Contracts\Cache\Repository as Cache;

/**
 * Normalised forecast with pressure dynamics.
 *
 * Providers are tried in configured order. Hours already in the past are kept for up to 48 h
 * from earlier forecasts of the same place, so pressure changes over 3–48 h can be shown;
 * such hours are labelled as earlier forecasts, not observations.
 */
final readonly class WeatherService
{
    private const int HISTORY_SECONDS = 48 * 3600;

    /** @param list<WeatherProvider> $providers */
    public function __construct(private array $providers, private Cache $cache) {}

    public function forecast(Coordinates $at, ?DateTimeImmutable $now = null): Forecast
    {
        $now ??= CarbonImmutable::now()->toDateTimeImmutable();
        $enabled = array_values(array_filter($this->providers, static fn(WeatherProvider $p): bool => $p->enabled()));
        if ($enabled === []) {
            throw WeatherErrorCode::NotConfigured->exception();
        }
        $forecast = null;
        foreach ($enabled as $provider) {
            try {
                $forecast = $provider->forecast($at);
                break;
            } catch (WeatherUnavailable) {
                continue;
            }
        }
        if (! $forecast instanceof ProviderForecast) {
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
