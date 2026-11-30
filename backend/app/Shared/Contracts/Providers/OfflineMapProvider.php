<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/**
 * Tiles that may be downloaded for offline use. Null when the licence forbids bulk download
 * of the area; the app then offers no offline map instead of scraping one.
 */
interface OfflineMapProvider extends DataProvider
{
    public function offlineTiles(BoundingBox $area, int $maxZoom): ?TileSource;
}
