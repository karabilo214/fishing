<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use App\Shared\Contracts\Providers\DataProvider;
use App\Shared\Contracts\Providers\GeoPoint;

/** A feed of official warnings that are in effect now (a full snapshot each time). */
interface WeatherAlertsProvider extends DataProvider
{
    public function enabled(): bool;

    /** A point inside the area the service warns for (used to pick it in the registry). */
    public function region(): GeoPoint;

    /**
     * @return list<WeatherAlert> every warning in effect (an unchanged feed is read from the last copy)
     * @throws WeatherUnavailable
     */
    public function current(float $timeoutSeconds): array;
}
