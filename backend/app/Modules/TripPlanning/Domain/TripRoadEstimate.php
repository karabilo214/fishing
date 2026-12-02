<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Domain;

use App\Shared\Contracts\Weather\ForecastWindowRequest;
use Carbon\CarbonImmutable;

/** @phpstan-type RoadPayload array{status:'available'|'no_route'|'unavailable',duration_seconds:int|null,distance_m:float|null,provider:string|null,attribution:string|null,fetched_at:string,geometry?:array{type:'MultiLineString',coordinates:list<list<array{float,float}>>}|null,geometry_status?:'available'|'unavailable',geometry_reason?:string|null,usage?:array{credits:int|null,budget_policy:'soft_actual_cost'|'proxy',charge_status:'settled'|'conservative'|'unknown'}} */
final readonly class TripRoadEstimate
{
    /** @param RoadPayload $payload */
    public function __construct(public array $payload) {}

    public static function unavailable(string $reason): self
    {
        return new self(['status' => 'unavailable', 'duration_seconds' => null, 'distance_m' => null, 'provider' => null, 'attribution' => null,
            'fetched_at' => ForecastWindowRequest::utc(CarbonImmutable::now()->toDateTimeImmutable()), 'geometry' => null, 'geometry_status' => 'unavailable',
            'geometry_reason' => $reason, 'usage' => ['credits' => null, 'budget_policy' => 'soft_actual_cost', 'charge_status' => 'unknown']]);
    }

}
