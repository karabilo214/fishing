<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

/** A waterbody's fused nearshore depth grid as sent to the app (no per-cell provenance). */
final readonly class DepthGrid
{
    /**
     * @param 'available'|'no_data'|'not_computed'|'pending'|'unavailable'|'provider_disabled' $status
     * @param list<array{origin_lon: float, origin_lat: float, cell_lon: float, cell_lat: float, width: int, height: int, depth_min_cm: string, depth_max_cm: string, quality: string}> $tiles
     * @param array{revision:string,features:list<array<string,mixed>>}|null $profileRelief
     */
    public function __construct(
        public string $waterbodyId,
        public string $status,
        public array $tiles = [],
        public ?string $attribution = null,
        public ?string $builtAt = null,
        public ?string $latestImageDate = null,
        public ?array $profileRelief = null,
        public bool $reliefCurrent = false,
        public bool $modelOnly = false,
    ) {}
}
