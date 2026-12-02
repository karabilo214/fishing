<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Weather;

use DateTimeImmutable;
use InvalidArgumentException;

/**
 * Stable forecast-window/v1 payload. Samples describe instants, never continuous
 * coverage, interpolation or a quality score. Empty local dates are compressed.
 *
 * @phpstan-type WindowHour array{time:string,local_time:string,kind:string,air_temperature_k:float|null,sea_level_pressure_pa:float|null,wind_speed_m_s:float|null,wind_gust_m_s:float|null,wind_direction_deg:float|null,relative_humidity:float|null,cloud_cover:float|null,precipitation_next_hour_m:float|null,thunder_probability:float|null,symbol:string|null,sources:list<string>,spread:\stdClass}
 * @phpstan-type WindowProvider array{id:string,issued_at:string,expires_at:string|null,licence:string,attribution:string,first_sample_at:string|null,last_sample_at:string|null,cadence_seconds:list<int>}
 * @phpstan-type WindowDay array{local_date:string,day_start_at:string,day_end_at:string,window_start_at:string,window_end_at:string,availability:'has_samples',sample_indices:list<int>}
 * @phpstan-type MissingDateRange array{local_start_date:string,local_end_exclusive_date:string,start_at:string,end_at:string,availability:'no_samples'}
 * @phpstan-type WindowPayload array{schema_version:'forecast-window/v1',location:array{latitude:float,longitude:float,precision_deg:float},requested_period:array{start_at:string,end_at:string,timezone:string},collected_at:string,availability:'has_samples'|'no_samples',horizon:array{first_sample_at:string|null,last_sample_at:string|null},providers:list<WindowProvider>,hours:list<WindowHour>,days:list<WindowDay>,missing_date_ranges:list<MissingDateRange>}
 */
final readonly class ForecastWindowResult
{
    /** @param WindowPayload $payload */
    public function __construct(public array $payload) {}

    /** Re-slice this exact source snapshot; no provider call or issue-time substitution. */
    public function clip(ForecastWindowRequest $request): self
    {
        $original = $this->payload['requested_period'];
        if ($request->timezone !== $original['timezone'] || $request->startAt < new DateTimeImmutable($original['start_at']) || $request->endAt > new DateTimeImmutable($original['end_at'])) {
            throw new InvalidArgumentException('A clipped window must be inside the original period and timezone.');
        }
        $payload = $this->payload;
        $hours = [];
        $dates = [];
        foreach ($payload['hours'] as $hour) {
            $time = new DateTimeImmutable($hour['time']);
            if ($time >= $request->startAt && $time < $request->endAt) {
                $dates[$time->setTimezone($request->zone)->format('Y-m-d')][] = count($hours);
                $hours[] = $hour;
            }
        }
        ksort($dates);
        $days = [];
        $ranges = [];
        $cursor = $request->startAt->setTimezone($request->zone)->setTime(0, 0);
        $last = $request->endAt->modify('-1 microsecond')->setTimezone($request->zone)->setTime(0, 0)->modify('+1 day')->setTime(0, 0);
        foreach ($dates as $date => $indices) {
            $start = new DateTimeImmutable($date . ' 00:00:00', $request->zone);
            $end = $start->modify('+1 day')->setTime(0, 0);
            if ($cursor < $start) {
                $ranges[] = self::missingRange($cursor, $start, $request);
            }
            $cursor = $end;
            $days[] = ['local_date' => $date, 'day_start_at' => ForecastWindowRequest::utc($start), 'day_end_at' => ForecastWindowRequest::utc($end),
                'window_start_at' => ForecastWindowRequest::utc(max($start, $request->startAt)),
                'window_end_at' => ForecastWindowRequest::utc(min($end, $request->endAt)), 'availability' => 'has_samples', 'sample_indices' => $indices];
        }
        if ($cursor < $last) {
            $ranges[] = self::missingRange($cursor, $last, $request);
        }
        $payload['requested_period'] = ['start_at' => ForecastWindowRequest::utc($request->startAt), 'end_at' => ForecastWindowRequest::utc($request->endAt), 'timezone' => $request->timezone];
        $payload['hours'] = $hours;
        $payload['days'] = $days;
        $payload['missing_date_ranges'] = $ranges;
        $payload['availability'] = $hours === [] ? 'no_samples' : 'has_samples';

        return new self($payload);
    }

    /** @return MissingDateRange */
    private static function missingRange(DateTimeImmutable $start, DateTimeImmutable $end, ForecastWindowRequest $request): array
    {
        return ['local_start_date' => $start->format('Y-m-d'), 'local_end_exclusive_date' => $end->format('Y-m-d'),
            'start_at' => ForecastWindowRequest::utc(max($start, $request->startAt)), 'end_at' => ForecastWindowRequest::utc(min($end, $request->endAt)), 'availability' => 'no_samples'];
    }
}
