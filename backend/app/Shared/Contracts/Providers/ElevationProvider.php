<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** Terrain elevation in metres above sea level. */
interface ElevationProvider extends DataProvider
{
    /**
     * @param list<GeoPoint> $points
     * @return list<float|null> one value per point, null where the provider has none
     * @throws ProviderUnavailable
     */
    public function elevations(array $points): array;
}
