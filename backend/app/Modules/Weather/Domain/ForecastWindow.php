<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use App\Shared\Contracts\Weather\ForecastWindowRequest;
use App\Shared\Contracts\Weather\ForecastWindowResult;
use DateTimeImmutable;

/** Slices only existing points; it never fills future time or derives an ETA. */
final class ForecastWindow
{
    private const array FIELDS = [
        'airTemperature' => 'air_temperature_k', 'seaLevelPressure' => 'sea_level_pressure_pa',
        'windSpeed' => 'wind_speed_m_s', 'windGust' => 'wind_gust_m_s', 'windDirection' => 'wind_direction_deg',
        'relativeHumidity' => 'relative_humidity', 'cloudCover' => 'cloud_cover',
        'precipitationNextHour' => 'precipitation_next_hour_m', 'thunderProbability' => 'thunder_probability',
    ];

    public static function slice(Forecast $forecast, ForecastWindowRequest $request, DateTimeImmutable $collectedAt): ForecastWindowResult
    {
        $hours = [];
        $dates = [];
        foreach ($forecast->hours as $hour) {
            if ($hour->time < $request->startAt || $hour->time >= $request->endAt) {
                continue;
            }
            $row = ['time' => ForecastWindowRequest::utc($hour->time), 'local_time' => $hour->time->setTimezone($request->zone)->format('Y-m-d\TH:i:sP'),
                'kind' => $hour->time < $forecast->currentHour ? 'earlier_forecast' : 'forecast'];
            $row['air_temperature_k'] = $hour->airTemperature;
            $row['sea_level_pressure_pa'] = $hour->seaLevelPressure;
            $row['wind_speed_m_s'] = $hour->windSpeed;
            $row['wind_gust_m_s'] = $hour->windGust;
            $row['wind_direction_deg'] = $hour->windDirection;
            $row['relative_humidity'] = $hour->relativeHumidity;
            $row['cloud_cover'] = $hour->cloudCover;
            $row['precipitation_next_hour_m'] = $hour->precipitationNextHour;
            $row['thunder_probability'] = $hour->thunderProbability;
            $time = $hour->time->getTimestamp();
            $row['symbol'] = $hour->symbol;
            $row['sources'] = $forecast->hourProviders[$time] ?? [];
            $row['spread'] = [];
            foreach ($forecast->spread[$time] ?? [] as $field => $spread) {
                $row['spread'][self::FIELDS[$field] ?? $field] = $spread;
            }
            $row['spread'] = (object) $row['spread'];
            $date = $hour->time->setTimezone($request->zone)->format('Y-m-d');
            $dates[$date][] = count($hours);
            $hours[] = $row;
        }
        ksort($dates);
        $days = [];
        foreach ($dates as $date => $indices) {
            $start = new DateTimeImmutable($date . ' 00:00:00', $request->zone);
            $end = $start->modify('+1 day')->setTime(0, 0);
            $days[] = ['local_date' => $date, 'day_start_at' => ForecastWindowRequest::utc($start), 'day_end_at' => ForecastWindowRequest::utc($end),
                'window_start_at' => ForecastWindowRequest::utc(max($start, $request->startAt)),
                'window_end_at' => ForecastWindowRequest::utc(min($end, $request->endAt)),
                'availability' => 'has_samples', 'sample_indices' => $indices];
        }
        $allTimes = array_map(static fn(WeatherHour $hour): DateTimeImmutable => $hour->time, $forecast->hours);
        return new ForecastWindowResult([
            'schema_version' => 'forecast-window/v1',
            'location' => ['latitude' => $request->location->latitude, 'longitude' => $request->location->longitude, 'precision_deg' => 0.01],
            'requested_period' => ['start_at' => ForecastWindowRequest::utc($request->startAt), 'end_at' => ForecastWindowRequest::utc($request->endAt), 'timezone' => $request->timezone],
            'collected_at' => ForecastWindowRequest::utc($collectedAt), 'availability' => $hours === [] ? 'no_samples' : 'has_samples',
            'horizon' => ['first_sample_at' => $allTimes === [] ? null : ForecastWindowRequest::utc(min($allTimes)),
                'last_sample_at' => $allTimes === [] ? null : ForecastWindowRequest::utc(max($allTimes))],
            'providers' => array_map(self::provider(...), $forecast->sources),
            'hours' => $hours, 'days' => $days, 'missing_date_ranges' => self::missing($request, array_keys($dates)),
        ]);
    }

    /** @return array{id:string,issued_at:string,expires_at:string|null,licence:string,attribution:string,first_sample_at:string|null,last_sample_at:string|null,cadence_seconds:list<int>} */
    private static function provider(ProviderForecast $source): array
    {
        $times = array_map(static fn(WeatherHour $hour): DateTimeImmutable => $hour->time, $source->hours);
        usort($times, static fn(DateTimeImmutable $a, DateTimeImmutable $b): int => $a <=> $b);
        $cadence = [];
        foreach ($times as $i => $time) {
            if ($i > 0) {
                $seconds = $time->getTimestamp() - $times[$i - 1]->getTimestamp();
                if ($seconds > 0) {
                    $cadence[$seconds] = $seconds;
                }
            }
        }
        sort($cadence);
        return ['id' => $source->provider, 'issued_at' => ForecastWindowRequest::utc($source->updatedAt),
            'expires_at' => $source->expiresAt === null ? null : ForecastWindowRequest::utc($source->expiresAt),
            'licence' => $source->licence, 'attribution' => $source->attribution,
            'first_sample_at' => $times === [] ? null : ForecastWindowRequest::utc($times[0]),
            'last_sample_at' => $times === [] ? null : ForecastWindowRequest::utc($times[count($times) - 1]),
            'cadence_seconds' => $cadence];
    }

    /** @param list<string> $dates
     * @return list<array{local_start_date:string,local_end_exclusive_date:string,start_at:string,end_at:string,availability:'no_samples'}>
     */
    private static function missing(ForecastWindowRequest $request, array $dates): array
    {
        $cursor = $request->startAt->setTimezone($request->zone)->setTime(0, 0);
        $last = $request->endAt->modify('-1 microsecond')->setTimezone($request->zone)->setTime(0, 0)->modify('+1 day')->setTime(0, 0);
        $ranges = [];
        foreach ($dates as $date) {
            $day = new DateTimeImmutable($date . ' 00:00:00', $request->zone);
            if ($cursor < $day) {
                $ranges[] = self::range($cursor, $day, $request);
            }
            $cursor = $day->modify('+1 day')->setTime(0, 0);
        }
        if ($cursor < $last) {
            $ranges[] = self::range($cursor, $last, $request);
        }
        return $ranges;
    }

    /** @return array{local_start_date:string,local_end_exclusive_date:string,start_at:string,end_at:string,availability:'no_samples'} */
    private static function range(DateTimeImmutable $start, DateTimeImmutable $end, ForecastWindowRequest $request): array
    {
        return ['local_start_date' => $start->format('Y-m-d'), 'local_end_exclusive_date' => $end->format('Y-m-d'),
            'start_at' => ForecastWindowRequest::utc(max($start, $request->startAt)),
            'end_at' => ForecastWindowRequest::utc(min($end, $request->endAt)), 'availability' => 'no_samples'];
    }
}
