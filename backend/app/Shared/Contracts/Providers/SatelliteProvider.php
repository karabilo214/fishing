<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** Satellite or aerial imagery tiles. */
interface SatelliteProvider extends DataProvider
{
    public function imagery(): TileSource;
}
