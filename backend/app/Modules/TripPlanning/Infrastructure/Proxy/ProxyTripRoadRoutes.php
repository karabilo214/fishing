<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Proxy;

use App\Modules\TripPlanning\Domain\TripRoadEstimate;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\TripPlanning\TripRoadRoutes;
use App\Shared\Exceptions\ApiException;

final readonly class ProxyTripRoadRoutes implements TripRoadRoutes
{
    public function __construct(private GeoAuthority $authority) {}

    public function estimate(GeoPoint $origin, GeoPoint $destination): array
    {
        try {
            return AuthorityRoadPayload::checked($this->authority->post('trips/route', [
                'origin' => ['latitude' => $origin->latitude, 'longitude' => $origin->longitude],
                'destination' => ['latitude' => $destination->latitude, 'longitude' => $destination->longitude],
            ]))->payload;
        } catch (ApiException) {
            // Weather and saved inputs remain usable. Never fall back to a vendor call.
            return TripRoadEstimate::unavailable('authority_unavailable')->payload;
        }
    }
}
