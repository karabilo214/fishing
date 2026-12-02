<?php

declare(strict_types=1);

namespace App\Modules\Weather\Application;

use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\Forecast;
use App\Modules\Weather\Domain\ForecastBlend;
use App\Modules\Weather\Domain\PressureTendency;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherErrorCode;
use App\Modules\Weather\Domain\WeatherHour;
use App\Modules\Weather\Domain\WeatherProvider;
use App\Modules\Weather\Domain\WeatherQuality;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use Illuminate\Contracts\Cache\Repository as Cache;

/**
 * Normalised forecast averaged over the weather providers covering a place (spec §4, 2.2.2).
 *
 * Every enabled provider whose registry coverage contains the point is asked through the
 * provider registry (circuit breaker, retries, quota, journal); one failing provider only
 * removes its opinion. Each answer is checked for impossible values, its original values are
 * kept (WeatherSamples), and the answers are averaged hour by hour (ForecastBlend) with the
 * disagreement exposed. Hours already in the past are kept for up to 48 h from earlier
 * forecasts of the same place, per provider, so pressure changes over 3–48 h can be shown;
 * the change is computed within each provider's own series and then averaged, so a provider
 * joining or dropping out never shows up as a pressure jump. Such hours are labelled as
 * earlier forecasts, not observations.
 */
final readonly class WeatherService
{
    private const int HISTORY_SECONDS = 48 * 3600;

    /** @param list<WeatherProvider> $providers adapters in preference order (the first symbol wins) */
    public function __construct(
        private array $providers,
        private ProviderCalls $calls,
        private Cache $cache,
        private WeatherSamples $samples,
    ) {}

    public function forecast(Coordinates $at, ?DateTimeImmutable $now = null, bool $includeHistory = true): Forecast
    {
        $now ??= CarbonImmutable::now()->toDateTimeImmutable();
        $adapters = array_values(array_filter($this->providers, static fn(WeatherProvider $p): bool => $p->enabled()));
        if ($adapters === []) {
            throw WeatherErrorCode::NotConfigured->exception();
        }
        $point = new GeoPoint($at->latitude, $at->longitude);
        $sources = [];
        $tendencies = [];
        $currentHour = $now->setTime((int) $now->format('H'), 0);
        foreach ($adapters as $adapter) {
            try {
                $fresh = $this->calls->call(
                    ProviderKind::Weather,
                    $point,
                    'forecast',
                    static fn(ProviderDefinition $p): ProviderForecast => $adapter->forecast($at, $p->timeoutSeconds),
                    [$adapter->id()],
                )->value;
            } catch (ProviderUnavailable) {
                continue; // outside its coverage, disabled in the registry, or failing: no opinion
            }
            [$checked, $rejected] = WeatherQuality::checkForecast($fresh);
            $this->samples->store($at, $checked, $rejected, $now);
            $series = $includeHistory ? $this->withHistory($at, $checked, $now) : $checked->hours;
            $sources[] = new ProviderForecast($checked->provider, $checked->licence, $checked->attribution, $checked->updatedAt, $checked->expiresAt, $series);
            $tendencies[] = PressureTendency::at($series, $currentHour);
        }
        if ($sources === []) {
            throw WeatherErrorCode::ProviderUnavailable->exception();
        }
        $blend = ForecastBlend::of($sources);
        $current = null;
        foreach ($blend->hours as $hour) {
            if ($hour->time <= $currentHour) {
                $current = $hour;
            }
        }

        return new Forecast(
            $at,
            $sources,
            $current,
            $current === null ? null : self::meanTendency($tendencies),
            $blend->hours,
            $currentHour,
            $blend->providers,
            $blend->spread,
        );
    }

    /**
     * @param list<array<string, float|null>> $tendencies
     * @return array<string, float|null>
     */
    private static function meanTendency(array $tendencies): array
    {
        $out = [];
        foreach (PressureTendency::WINDOWS_HOURS as $window) {
            $known = array_values(array_filter(array_map(static fn(array $t): ?float => $t[$window . 'h'] ?? null, $tendencies), static fn(?float $v): bool => $v !== null));
            $out[$window . 'h'] = $known === [] ? null : array_sum($known) / count($known);
        }

        return $out;
    }

    /** @return list<WeatherHour> */
    private function withHistory(Coordinates $at, ProviderForecast $forecast, DateTimeImmutable $now): array
    {
        // v2: plain arrays; v1 held objects, which a serializing cache cannot return.
        $key = 'weather:history:v2:' . $forecast->provider . ':' . $at->key();
        $cutoff = $now->getTimestamp() - self::HISTORY_SECONDS;
        /** @var array<int, WeatherHour> $series */
        $series = [];
        $cached = $this->cache->get($key, []);
        foreach (is_array($cached) ? $cached : [] as $item) {
            if (is_array($item) && is_int($item['t'] ?? null) && is_array($item['v'] ?? null)) {
                /** @var array{t: int, v: list<float|null>, s: string|null} $item */
                $series[$item['t']] = WeatherHour::fromArray($item);
            }
        }
        foreach ($forecast->hours as $hour) {
            $series[$hour->time->getTimestamp()] = $hour;
        }
        $series = array_filter($series, static fn(WeatherHour $h): bool => $h->time->getTimestamp() >= $cutoff);
        ksort($series);
        $this->cache->put($key, array_values(array_map(static fn(WeatherHour $h): array => $h->toArray(), $series)), self::HISTORY_SECONDS + 3600);

        return array_values($series);
    }
}
