<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** Water temperature, level and discharge (roadmap 2.2.6). */
interface HydrologyProvider extends DataProvider
{
    /**
     * Latest value near the point, or null when the provider has nothing relevant there.
     *
     * @throws ProviderUnavailable
     */
    public function latest(GeoPoint $at, HydrologyQuantity $quantity): ?HydrologyReading;
}
