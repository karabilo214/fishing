<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Application;

use App\Modules\TripPlanning\Domain\TripCalendar;
use App\Modules\TripPlanning\Domain\TripPreviewResult;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\TripPlanning\TripRoadRoutes;
use App\Shared\Contracts\Weather\ForecastWindowRequest;
use App\Shared\Contracts\Weather\WeatherForecastWindows;
use App\Shared\Exceptions\ApiException;
use InvalidArgumentException;

final readonly class TripPreview
{
    public function __construct(private TripRoadRoutes $routes, private WeatherForecastWindows $weather) {}

    /** @param array<string,mixed> $draft
     */
    public function preview(array $draft): TripPreviewResult
    {
        $origin = is_array($draft['origin'] ?? null) ? $draft['origin'] : [];
        $destination = is_array($draft['destination'] ?? null) ? $draft['destination'] : [];
        $from = self::point($origin);
        $to = self::point($destination);
        $road = $from !== null && $to !== null ? $this->routes->estimate($from, $to) : [
            'status' => 'unavailable', 'duration_seconds' => null, 'distance_m' => null, 'provider' => null, 'attribution' => null, 'fetched_at' => null];
        $arrival = ['status' => 'unavailable', 'basis' => null, 'earliest_at' => null, 'latest_exclusive_at' => null,
            'destination_local_start_date' => null, 'destination_local_end_exclusive_date' => null, 'reason' => 'missing_departure_timezone_or_duration'];
        $manual = $draft['planned_travel_seconds'] ?? null;
        $elapsed = is_int($manual) ? $manual : $road['duration_seconds'];
        $arrivalWindow = null;
        $departure = $draft['departure_date'] ?? null;
        $originZone = $origin['timezone'] ?? null;
        $destinationZone = $destination['timezone'] ?? null;
        if (is_string($departure) && is_string($originZone) && is_string($destinationZone) && is_int($elapsed)) {
            try {
                $arrivalWindow = TripCalendar::arrival(TripCalendar::departure($departure, $originZone), $elapsed);
                $dates = TripCalendar::localDates($arrivalWindow, $destinationZone);
                $arrival = ['status' => 'available', 'basis' => is_int($manual) ? 'manual' : 'road_only',
                    'earliest_at' => ForecastWindowRequest::utc($arrivalWindow->start), 'latest_exclusive_at' => ForecastWindowRequest::utc($arrivalWindow->end),
                    'destination_local_start_date' => $dates['start_date'], 'destination_local_end_exclusive_date' => $dates['end_date_exclusive'], 'reason' => null];
            } catch (InvalidArgumentException) {
                $arrival['reason'] = 'calendar_out_of_range';
            }
        }
        $stayForecast = ['status' => 'unavailable', 'window' => null, 'reason' => 'missing_stay_or_destination_timezone'];
        $after = ['status' => 'unavailable', 'window' => null, 'uncertain_until_at' => $arrival['latest_exclusive_at'], 'reason' => 'arrival_unknown'];
        $stay = is_array($draft['stay'] ?? null) ? $draft['stay'] : [];
        if ($to !== null && is_string($destinationZone) && is_string($stay['start_date'] ?? null) && is_string($stay['end_exclusive_date'] ?? null)) {
            try {
                $start = TripCalendar::departure($stay['start_date'], $destinationZone)->start;
                $end = TripCalendar::departure($stay['end_exclusive_date'], $destinationZone)->start;
                $window = $this->weather->window(new ForecastWindowRequest($to, $start, $end, $destinationZone));
                $stayForecast = ['status' => 'available', 'window' => $window->payload, 'reason' => null];
                if ($arrivalWindow !== null) {
                    $afterStart = max($start, $arrivalWindow->start);
                    $after = $afterStart >= $end ? ['status' => 'unavailable', 'window' => null, 'uncertain_until_at' => $arrival['latest_exclusive_at'], 'reason' => 'stay_before_arrival'] : [
                        'status' => 'available', 'window' => $window->clip(new ForecastWindowRequest($to, $afterStart, $end, $destinationZone))->payload,
                        'uncertain_until_at' => $arrival['latest_exclusive_at'], 'reason' => null];
                }
            } catch (InvalidArgumentException) {
                $stayForecast['reason'] = 'calendar_out_of_range';
            } catch (ApiException) {
                $stayForecast['reason'] = 'weather_unavailable';
                $after['reason'] = 'weather_unavailable';
            }
        }

        return new TripPreviewResult(['schema_version' => 'trip-preview/v1', 'road' => $road, 'arrival' => $arrival, 'stay_forecast' => $stayForecast, 'after_arrival_forecast' => $after]);
    }

    /** @param array<array-key,mixed> $place */
    private static function point(array $place): ?GeoPoint
    {
        return is_numeric($place['latitude'] ?? null) && is_numeric($place['longitude'] ?? null)
            ? new GeoPoint((float) $place['latitude'], (float) $place['longitude']) : null;
    }
}
