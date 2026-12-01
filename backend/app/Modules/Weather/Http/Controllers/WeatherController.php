<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Controllers;

use App\Modules\Weather\Application\WeatherAlerts;
use App\Modules\Weather\Application\WeatherService;
use App\Modules\Weather\Domain\Astronomy;
use App\Modules\Weather\Http\Requests\LocationRequest;
use App\Modules\Weather\Http\Resources\ForecastResource;
use App\Modules\Weather\Http\Resources\WeatherAlertResource;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use Illuminate\Http\JsonResponse;
use stdClass;

final readonly class WeatherController
{
    public function __construct(private WeatherService $weather, private WeatherAlerts $alerts) {}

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
     * Official weather warnings in effect at a point, most severe first, exactly as issued.
     *
     * `covered_by` lists the warning services responsible for the point: an empty `data` with
     * an empty `covered_by` means no service warns here, not that the weather is calm.
     * Available without an account.
     */
    public function alerts(LocationRequest $request): JsonResponse
    {
        $at = $request->coordinates();
        $now = CarbonImmutable::now()->toDateTimeImmutable();

        return new JsonResponse([
            /** @var list<WeatherAlertResource> */
            'data' => array_map(static fn(stdClass $row): array => new WeatherAlertResource($row)->toArray($request), $this->alerts->at($at, $now)),
            'meta' => [
                /** @var list<array{id: string, attribution: string}> */
                'covered_by' => $this->alerts->coveredBy($at),
            ],
        ]);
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
