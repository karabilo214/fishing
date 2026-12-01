<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

/** A cell of a statistical depth model, never a sounding or a precise casting target. */
final readonly class ModelDepthSample
{
    public function __construct(
        public string $waterbodyId,
        public string $status,
        public ?float $depthM = null,
        public ?string $dataset = null,
        public ?string $attribution = null,
        public ?string $licence = null,
        public ?string $verticalReference = null,
        public ?float $cellWidthM = null,
        public ?float $cellHeightM = null,
        public ?string $resampling = null,
    ) {}
}
