<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/**
 * Measured depth zones from a live source, in the import format of `tools/geodata`: the
 * dataset description first, then zones with `depth_min_m` and `depth_max_m`. Modelled
 * depths are not delivered through this contract.
 */
interface BathymetryProvider extends DataProvider
{
    /**
     * @return iterable<int, array<string, mixed>>
     * @throws ProviderUnavailable
     */
    public function depthZones(BoundingBox $area): iterable;
}
