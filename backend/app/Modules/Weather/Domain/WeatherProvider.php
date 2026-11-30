<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use App\Shared\Contracts\Providers\DataProvider;

interface WeatherProvider extends DataProvider
{
    /** Whether the operator has configured what the provider's terms require. */
    public function enabled(): bool;

    /** @throws WeatherUnavailable */
    public function forecast(Coordinates $at, float $timeoutSeconds): ProviderForecast;
}
