<?php

declare(strict_types=1);

namespace App\Shared\Contracts\TripPlanning;

use App\Shared\Contracts\Providers\GeoPoint;

interface TripRoadRoutes
{
    /** @return array{status:'available'|'no_route'|'unavailable',duration_seconds:int|null,distance_m:float|null,provider:string|null,attribution:string|null,fetched_at:string} */
    public function estimate(GeoPoint $origin, GeoPoint $destination): array;
}
