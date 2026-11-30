<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** Routes to a waterbody or spot (roadmaps 2.4.3, 3.3). */
interface RoutingProvider extends DataProvider
{
    /** Whether the adapter is configured (e.g. has its key). */
    public function enabled(): bool;

    /**
     * Null when the provider knows no route for this mode (e.g. across water).
     *
     * @throws ProviderUnavailable
     */
    public function route(GeoPoint $from, GeoPoint $to, TravelMode $mode, float $timeoutSeconds = 10.0): ?Route;
}
