<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/**
 * Waterbody geometries from a live source. Features use the import format of
 * `tools/geodata` (GeoJSON with `source`, `source_id`, `kind`, `area_m2`, statuses).
 */
interface WaterbodyProvider extends DataProvider
{
    /**
     * @return iterable<int, array<string, mixed>>
     * @throws ProviderUnavailable
     */
    public function waterbodies(BoundingBox $area): iterable;
}
