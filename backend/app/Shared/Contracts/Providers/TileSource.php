<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/**
 * Raster or vector tiles of a map, satellite or offline provider. `maxCacheSeconds` carries
 * the provider's caching limit; null means the terms set none.
 */
final readonly class TileSource
{
    public function __construct(
        public string $urlTemplate,
        public string $format,
        public int $minZoom,
        public int $maxZoom,
        public int $tileSize,
        public string $attribution,
        public ?int $maxCacheSeconds,
    ) {}
}
