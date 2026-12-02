<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Resources;

use App\Modules\TripPlanning\Domain\TripRoadEstimate;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin TripRoadEstimate */
final class TripRoadResource extends JsonResource
{
    /** @return array{status:'available'|'no_route'|'unavailable',duration_seconds:int|null,distance_m:float|null,provider:string|null,attribution:string|null,fetched_at:string,geometry?:array{type:'MultiLineString',coordinates:list<list<array{float,float}>>}|null,geometry_status?:'available'|'unavailable',geometry_reason?:string|null,usage?:array{credits:int|null,budget_policy:'soft_actual_cost'|'proxy',charge_status:'settled'|'conservative'|'unknown'}} */
    public function toArray(Request $request): array
    {
        /** @var TripRoadEstimate $result */
        $result = $this->resource;
        return $result->payload;
    }
}
