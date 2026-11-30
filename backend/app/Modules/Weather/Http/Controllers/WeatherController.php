<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Controllers;

use App\Modules\Weather\Application\WeatherService;
use App\Modules\Weather\Domain\Astronomy;
use App\Modules\Weather\Http\Requests\LocationRequest;
use App\Modules\Weather\Http\Resources\ForecastResource;
use DateTimeImmutable;
use Illuminate\Http\JsonResponse;

final readonly class WeatherController
{
    public function __construct(private WeatherService $weather) {}

    /**
     * Hourly forecast with current conditions and pressure change over 3/6/12/24/48 h.
     *
     * Coordinates are rounded to 0.01°; values are in base units (K, Pa, m/s, fractions, m).
     * Available without an account.
     */
    public function forecast(LocationRequest $request): ForecastResource
    {
        return new ForecastResource($this->weather->forecast($request->coordinates()));
    }

    /**
     * Sunrise, sunset, day length and lunar phase computed locally for a UTC date.
     */
    public function astronomy(LocationRequest $request): JsonResponse
    {
        $at = $request->coordinates();
        $date = $request->validated('date');
        $day = new DateTimeImmutable(is_string($date) ? $date : 'today');

        return new JsonResponse(['data' => Astronomy::day($day, $at->latitude, $at->longitude)]);
    }
}
