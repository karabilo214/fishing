<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Controllers;

use App\Modules\Weather\Http\Requests\ForecastWindowHttpRequest;
use App\Modules\Weather\Http\Resources\ForecastWindowResource;
use App\Shared\Contracts\Weather\WeatherForecastWindows;

final readonly class ForecastWindowController
{
    public function __construct(private WeatherForecastWindows $windows) {}

    /**
     * Existing forecast samples within an explicit half-open UTC period, grouped by IANA local date.
     * Samples never imply continuous coverage. Missing ranges describe entirely empty local dates.
     * Source issue times, expiry and observed cadence are preserved; no long-range forecast is invented.
     * Available without an account. Payload follows the stable forecast-window/v1 shared contract.
     */
    public function __invoke(ForecastWindowHttpRequest $request): ForecastWindowResource
    {
        return new ForecastWindowResource($this->windows->window($request->window()));
    }
}
