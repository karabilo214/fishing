<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Proxy;

use App\Modules\TripPlanning\Domain\TripRoadEstimate;
use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyRoutes;
use App\Shared\Contracts\Weather\ForecastWindowRequest;

/** @phpstan-import-type RoadPayload from TripRoadEstimate */
final class AuthorityRoadPayload
{
    /** Validate an authority response before it can reach any local snapshot.
     * @param array<string,mixed> $data
     */
    public static function checked(array $data): TripRoadEstimate
    {
        $status = $data['status'] ?? null;
        $duration = $data['duration_seconds'] ?? null;
        $distance = $data['distance_m'] ?? null;
        $provider = $data['provider'] ?? null;
        $geometry = GeoapifyRoutes::geometry($data['geometry'] ?? null);
        $usage = $data['usage'] ?? null;
        if (! in_array($status, ['available', 'no_route', 'unavailable'], true)
            || ($duration !== null && (! is_int($duration) || $duration < 0))
            || ($distance !== null && ((! is_int($distance) && ! is_float($distance)) || ! is_finite((float) $distance) || $distance < 0))
            || ! in_array($provider, [null, GeoapifyRoutes::ID], true)
            || ! is_string($data['fetched_at'] ?? null) || ForecastWindowRequest::parseUtc($data['fetched_at']) === null
            || ! in_array($data['geometry_status'] ?? null, ['available', 'unavailable'], true)
            || (($data['geometry_status'] === 'available') !== ($geometry !== null))
            || (($data['geometry'] ?? null) !== null && $geometry === null)
            || ! is_array($usage) || ($usage['budget_policy'] ?? null) !== 'soft_actual_cost'
            || ! in_array($usage['charge_status'] ?? null, ['settled', 'conservative', 'unknown'], true)
            || ! array_key_exists('credits', $usage) || ($usage['credits'] !== null && (! is_int($usage['credits']) || $usage['credits'] < 0))
            || ($status === 'available' && ($duration === null || $distance === null || $provider !== GeoapifyRoutes::ID))
            || ($status !== 'available' && ($geometry !== null || $duration !== null || $distance !== null))
            || ($usage['charge_status'] === 'settled' && (! is_int($usage['credits']) || $usage['credits'] < 2))
            || ($usage['charge_status'] !== 'settled' && $usage['credits'] !== null)) {
            throw GeoAuthority::unavailable();
        }
        foreach (['attribution', 'geometry_reason'] as $field) {
            if (! array_key_exists($field, $data) || ($data[$field] !== null && ! is_string($data[$field]))) {
                throw GeoAuthority::unavailable();
            }
        }
        /** @var RoadPayload $data */
        return new TripRoadEstimate($data);
    }
}
