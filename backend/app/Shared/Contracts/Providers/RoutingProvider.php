<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** Routes to a waterbody or spot (roadmap 3.3). */
interface RoutingProvider extends DataProvider
{
    /** @throws ProviderUnavailable */
    public function route(GeoPoint $from, GeoPoint $to, TravelMode $mode): Route;
}
