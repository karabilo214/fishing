<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Domain\DepthMode;

/** Depth information of one waterbody with its mode and provenance. */
final readonly class WaterbodyDepths
{
    /**
     * @param list<array{id: string, provider: string, title: string, licence: string, attribution: string, data_date: ?string, scale: ?string, quality: string, vertical_reference: string}> $datasets
     * @param list<array{dataset: string, depth_min_m: float, depth_max_m: float, geometry: array<string, mixed>}> $zones
     */
    public function __construct(
        public string $waterbodyId,
        public DepthMode $mode,
        public ?float $meanDepthM,
        public ?string $meanDepthStatus,
        public string $meanDepthSource,
        public array $datasets,
        public array $zones,
    ) {}

    /**
     * The deepest measured class as a range: the survey classes do not give an exact maximum.
     *
     * @return array{min_m: float, max_m: float}|null
     */
    public function deepestZone(): ?array
    {
        $deepest = null;
        foreach ($this->zones as $zone) {
            if ($deepest === null || $zone['depth_max_m'] > $deepest['max_m']) {
                $deepest = ['min_m' => $zone['depth_min_m'], 'max_m' => $zone['depth_max_m']];
            }
        }

        return $deepest;
    }
}
