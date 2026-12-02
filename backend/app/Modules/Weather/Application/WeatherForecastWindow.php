<?php

declare(strict_types=1);

namespace App\Modules\Weather\Application;

use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\ForecastWindow;
use App\Shared\Contracts\Weather\ForecastWindowRequest;
use App\Shared\Contracts\Weather\ForecastWindowResult;
use App\Shared\Contracts\Weather\WeatherForecastWindows;
use Carbon\CarbonImmutable;

final readonly class WeatherForecastWindow implements WeatherForecastWindows
{
    public function __construct(private WeatherService $weather) {}

    public function window(ForecastWindowRequest $request): ForecastWindowResult
    {
        $now = CarbonImmutable::now()->toDateTimeImmutable();
        $forecast = $this->weather->forecast(new Coordinates($request->location->latitude, $request->location->longitude), $now, false);

        return ForecastWindow::slice($forecast, $request, $now);
    }
}
