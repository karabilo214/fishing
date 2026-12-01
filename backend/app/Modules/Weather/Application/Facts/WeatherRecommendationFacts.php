<?php

declare(strict_types=1);

namespace App\Modules\Weather\Application\Facts;

use App\Modules\Weather\Application\WeatherAlerts;
use App\Modules\Weather\Application\WeatherService;
use App\Modules\Weather\Domain\Astronomy;
use App\Modules\Weather\Domain\Coordinates;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\DailyFactSource;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Exceptions\ApiException;
use DateTimeImmutable;
use DateTimeZone;

final readonly class WeatherRecommendationFacts implements DailyFactSource
{
    public function __construct(private WeatherService $weather, private WeatherAlerts $alerts) {}

    public function collect(DailyFactsRequest $request, GeoPoint $location): array
    {
        $at = new Coordinates($location->latitude, $location->longitude);
        $result = ['astronomy' => $this->astronomy($request, $at)];
        try {
            $result['weather'] = $this->forecast($request, $at);
        } catch (ApiException $error) {
            if (! in_array($error->errorCode, ['weather_provider_unavailable', 'weather_not_configured'], true)) {
                throw $error;
            }
            $result['weather'] = FactSection::missing($error->errorCode);
        }
        $covered = $this->alerts->coveredBy($at);
        $items = [];
        foreach ($this->alerts->at($at, $request->start) as $row) {
            if (is_string($row->onset) && new DateTimeImmutable($row->onset) >= $request->end) {
                continue;
            }
            $texts = is_string($row->texts) ? json_decode($row->texts, true, 512, JSON_THROW_ON_ERROR) : null;
            $items[] = ['provider' => $row->provider_id, 'source_id' => $row->source_id, 'event' => $row->event,
                'event_name' => $row->event_name, 'severity' => $row->severity, 'certainty' => $row->certainty,
                'urgency' => $row->urgency, 'level' => $row->level, 'onset' => $row->onset,
                'expires' => $row->expires, 'sent' => $row->sent, 'texts' => $texts, 'web' => $row->web,
                'attribution' => $row->attribution, 'licence' => $row->licence];
        }
        $result['weather_alerts'] = FactSection::known(
            ['covered_by' => $covered, 'alerts' => $items],
            $covered,
            partialReason: $covered === [] ? 'outside_provider_coverage' : 'feed_freshness_unverified',
        );

        return $result;
    }

    private function forecast(DailyFactsRequest $request, Coordinates $at): FactSection
    {
        $forecast = $this->weather->forecast($at, $request->collectedAt);
        $hours = [];
        $expires = null;
        $unknownValidity = false;
        $sources = [];
        foreach ($forecast->sources as $source) {
            $unknownValidity = $unknownValidity || $source->expiresAt === null;
            $sources[] = ['id' => $source->provider, 'licence' => $source->licence, 'attribution' => $source->attribution,
                'updated_at' => $source->updatedAt->format(DATE_ATOM), 'expires_at' => $source->expiresAt?->format(DATE_ATOM)];
            if ($source->expiresAt !== null && ($expires === null || $source->expiresAt < $expires)) {
                $expires = $source->expiresAt;
            }
        }
        foreach ($forecast->hours as $hour) {
            if ($hour->time < $request->start || $hour->time >= $request->end) {
                continue;
            }
            $timestamp = $hour->time->getTimestamp();
            $hours[] = ['time' => $hour->time->setTimezone(new DateTimeZone('UTC'))->format(DATE_ATOM),
                'kind' => $hour->time < $forecast->currentHour ? 'earlier_forecast' : 'forecast',
                'air_temperature_k' => $hour->airTemperature, 'sea_level_pressure_pa' => $hour->seaLevelPressure,
                'wind_speed_m_s' => $hour->windSpeed, 'wind_gust_m_s' => $hour->windGust,
                'wind_direction_deg' => $hour->windDirection, 'relative_humidity' => $hour->relativeHumidity,
                'cloud_cover' => $hour->cloudCover, 'precipitation_next_hour_m' => $hour->precipitationNextHour,
                'thunder_probability' => $hour->thunderProbability, 'symbol' => $hour->symbol,
                'sources' => $forecast->hourProviders[$timestamp] ?? [], 'spread' => $forecast->spread[$timestamp] ?? []];
        }
        if ($hours === []) {
            return FactSection::known(['hours' => [], 'pressure_change_pa' => null], $sources, $expires, 'outside_forecast_coverage');
        }
        $times = array_column($hours, 'time');
        $known = array_fill_keys(array_map(static fn(string $time): int => (new DateTimeImmutable($time))->getTimestamp(), $times), true);
        $complete = true;
        for ($time = $request->start->getTimestamp(); $time < $request->end->getTimestamp(); $time += 3600) {
            if (! isset($known[$time])) {
                $complete = false;
            }
        }
        $sameDay = $request->collectedAt >= $request->start && $request->collectedAt < $request->end;

        return FactSection::known(['hours' => $hours, 'pressure_change_pa' => $sameDay ? $forecast->pressureChange : null,
            'pressure_change_at' => $sameDay ? $forecast->currentHour->format(DATE_ATOM) : null,
            'location_precision_deg' => 0.01], $sources, $expires, ! $complete ? 'incomplete_hourly_coverage' : ($unknownValidity ? 'validity_unknown' : null));
    }

    private function astronomy(DailyFactsRequest $request, Coordinates $at): FactSection
    {
        $utc = new DateTimeZone('UTC');
        $anchor = $request->start->setTimezone($utc)->setTime(0, 0);
        $events = [];
        for ($offset = -1; $offset <= 2; $offset++) {
            $day = Astronomy::day($anchor->modify(sprintf('%+d days', $offset)), $at->latitude, $at->longitude);
            foreach (['sunrise', 'sunset'] as $key) {
                $value = $day[$key];
                if (is_string($value)) {
                    $time = new DateTimeImmutable($value);
                    if ($time >= $request->start && $time < $request->end) {
                        $events[$key . ':' . $value] = ['type' => $key, 'time' => $value];
                    }
                }
            }
        }
        usort($events, static fn(array $a, array $b): int => strcmp($a['time'], $b['time']));
        $noon = $request->start->setTime(12, 0);
        $phase = Astronomy::moonPhase($noon);
        $localDay = Astronomy::day($noon, $at->latitude, $at->longitude);

        return FactSection::known(
            ['solar_events' => $events, 'polar' => $localDay['polar'],
                'moon_phase' => $phase['phase'], 'moon_illuminated_fraction' => $phase['illuminated_fraction'],
                'moon_phase_at' => $noon->setTimezone($utc)->format(DATE_ATOM), 'moonrise' => null, 'moonset' => null],
            [['id' => 'noaa-meeus-local-approximation', 'method' => $localDay['method']]],
            partialReason: 'moonrise_moonset_unavailable',
        );
    }
}
