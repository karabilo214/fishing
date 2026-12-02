<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Weather;

interface WeatherForecastWindows
{
    /** Fetches a present forecast issue, then slices the requested interval. */
    public function window(ForecastWindowRequest $request): ForecastWindowResult;
}
