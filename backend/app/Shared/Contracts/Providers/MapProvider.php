<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** Base map tiles (roadmap 2.4.2). */
interface MapProvider extends DataProvider
{
    public function tiles(): TileSource;
}
