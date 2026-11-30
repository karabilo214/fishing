<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

interface WeatherProvider
{
    public function id(): string;

    public function enabled(): bool;

    /** @throws WeatherUnavailable */
    public function forecast(Coordinates $at): ProviderForecast;
}
