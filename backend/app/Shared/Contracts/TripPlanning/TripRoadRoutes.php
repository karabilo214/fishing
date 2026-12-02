<?php

declare(strict_types=1);

namespace App\Shared\Contracts\TripPlanning;

use App\Shared\Contracts\Providers\GeoPoint;

interface TripRoadRoutes
{
    /** @return array{status:'available'|'no_route'|'unavailable',duration_seconds:int|null,distance_m:float|null,provider:string|null,attribution:string|null,fetched_at:string,geometry?:array{type:'MultiLineString',coordinates:list<list<array{float,float}>>}|null,geometry_status?:'available'|'unavailable',geometry_reason?:string|null,usage?:array{credits:int|null,budget_policy:'soft_actual_cost'|'proxy',charge_status:'settled'|'conservative'|'unknown'}} */
    public function estimate(GeoPoint $origin, GeoPoint $destination): array;
}
